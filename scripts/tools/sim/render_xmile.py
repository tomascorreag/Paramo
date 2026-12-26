# /// script
# requires-python = "==3.13.*"  # matplotlib 3.9.2 has no wheel for newer CPython
# dependencies = ["pysd==3.14.0", "sympy==1.13.3", "networkx==3.4.2", "matplotlib==3.9.2"]
# ///
"""Draw design/paramo_sim.xmile as a signed stock-and-flow diagram.

    uv run scripts/tools/sim/render_xmile.py                 # -> preview_out/paramo_sim.{png,svg}
    uv run scripts/tools/sim/render_xmile.py --out some/dir --report

Everything drawn comes from the XMILE file. Nothing about signs or loops is
written by hand:

- Positions, flows and connectors come from the file's <views>.
- Link polarity is derived. Each equation is parsed into sympy, differentiated
  with respect to each input, and the sign of that derivative is sampled at
  every quarter day of two PySD runs (the no-player default and one with every
  player lever on). All samples >= 0 is "+", all <= 0 is "-", both is "±".
  XMILE 1.0 has no polarity attribute, so this is the only source of truth.
- Loops are every simple cycle in the full equation graph (not just the drawn
  part) through a stock, signed by the product of their links: an even number
  of "-" is reinforcing (R), odd is balancing (B), any "±" is unsigned (?).
- Player levers are the <group name="Player levers"> members.

It also lints the view: a connector with no equation behind it is an error, and
an equation dependency between two drawn variables with no connector is listed.
"""
from __future__ import annotations

import argparse
import math
import re
import shutil
import sys
import tempfile
import textwrap
import xml.etree.ElementTree as ET
from dataclasses import dataclass, field
from pathlib import Path

import matplotlib
matplotlib.use("Agg")
import matplotlib.pyplot as plt  # noqa: E402
import networkx as nx  # noqa: E402
import pysd  # noqa: E402
import sympy as sp  # noqa: E402
from matplotlib.patches import Circle, Ellipse, FancyArrowPatch, Rectangle  # noqa: E402

ROOT = Path(__file__).resolve().parents[3]
MODEL = ROOT / "design" / "paramo_sim.xmile"
NS = {"x": "http://docs.oasis-open.org/xmile/ns/XMILE/v1.0"}
PLAYER_LEVERS = {"player_douse_per_day": 20, "player_plant_per_day": 2,
                 "player_unlock_tokens_per_day": 2, "player_walk_steps_per_day": 200,
                 "fence_trample_factor": 0.8, "player_fence_per_day": 1,
                 "plant_share_espeletia": 0.5, "plant_share_hypericum": 0.25}


def canon(name: str) -> str:
    """XMILE names are case-insensitive and treat space and _ alike."""
    return re.sub(r"[\s_]+", "_", name.strip()).lower()


# ---------------------------------------------------------------- model ----

@dataclass
class Var:
    name: str
    kind: str                     # stock | flow | aux
    eqn: str
    inflows: list[str] = field(default_factory=list)
    outflows: list[str] = field(default_factory=list)
    gf: list[float] | None = None
    doc: str = ""


def load_model(path: Path):
    root = ET.parse(path).getroot()
    model = root.find("x:model", NS)
    vars_: dict[str, Var] = {}
    groups: dict[str, set[str]] = {}
    for el in model.find("x:variables", NS):
        tag = el.tag.split("}")[1]
        if tag == "group":
            groups[el.get("name")] = {canon(e.get("name")) for e in el.findall("x:entity", NS)}
            continue
        if tag not in ("stock", "flow", "aux"):
            continue
        v = Var(canon(el.get("name")), tag, (el.findtext("x:eqn", "", NS) or "").strip(),
                doc=el.findtext("x:doc", "", NS) or "")
        v.inflows = [canon(e.text) for e in el.findall("x:inflow", NS)]
        v.outflows = [canon(e.text) for e in el.findall("x:outflow", NS)]
        g = el.find("x:gf", NS)
        if g is not None:
            v.gf = [float(p) for p in g.findtext("x:ypts", "", NS).split(",")]
        vars_[v.name] = v
    view = model.find("x:views/x:view", NS)
    return vars_, groups, view


# ------------------------------------------------- equation -> sympy ------

TOKEN = re.compile(r"\s*(?:(\d+\.?\d*(?:[eE][-+]?\d+)?|\.\d+)|([A-Za-z_][A-Za-z0-9_$]*)"
                   r"|(<=|>=|<>|[-+*/^()<>=,]))")
FUNCS = {"min": sp.Min, "max": sp.Max, "exp": sp.exp, "ln": sp.log, "sqrt": sp.sqrt,
         "abs": sp.Abs,
         # INT is monotone non-decreasing; for a sign it is the identity.
         "int": lambda x: x}


class Parser:
    """Recursive descent over XMILE 1.0 expression syntax (spec 3.3.1)."""

    def __init__(self, text: str, syms: dict[str, sp.Symbol]):
        self.toks, pos = [], 0
        text = text.strip()
        while pos < len(text):
            m = TOKEN.match(text, pos)
            if not m or m.end() == pos:
                raise SyntaxError(f"bad token at {text[pos:pos + 20]!r}")
            num, ident, op = m.groups()
            self.toks.append(("num", num) if num else ("id", ident) if ident else ("op", op))
            pos = m.end()
        self.i, self.syms = 0, syms

    def peek(self, kind=None, val=None):
        if self.i >= len(self.toks):
            return False
        k, v = self.toks[self.i]
        return (kind is None or k == kind) and (val is None or v.lower() == val.lower())

    def take(self, kind=None, val=None):
        if not self.peek(kind, val):
            raise SyntaxError(f"expected {val or kind} at token {self.i}: {self.toks[self.i:self.i + 3]}")
        self.i += 1
        return self.toks[self.i - 1][1]

    def parse(self):
        e = self.expr()
        if self.i != len(self.toks):
            raise SyntaxError(f"trailing tokens {self.toks[self.i:]}")
        return e

    def expr(self):
        if self.peek("id", "if"):
            self.take()
            c = self.expr()
            self.take("id", "then")
            a = self.expr()
            self.take("id", "else")
            b = self.expr()
            return sp.Piecewise((a, c), (b, True))
        return self.or_()

    def or_(self):
        e = self.and_()
        while self.peek("id", "or"):
            self.take()
            e = sp.Or(e, self.and_())
        return e

    def and_(self):
        e = self.not_()
        while self.peek("id", "and"):
            self.take()
            e = sp.And(e, self.not_())
        return e

    def not_(self):
        if self.peek("id", "not"):
            self.take()
            return sp.Not(self.not_())
        return self.comp()

    def comp(self):
        e = self.add()
        for op, f in (("<=", sp.Le), (">=", sp.Ge), ("<>", sp.Ne), ("<", sp.Lt), (">", sp.Gt), ("=", sp.Eq)):
            if self.peek("op", op):
                self.take()
                return f(e, self.add())
        return e

    def add(self):
        e = self.mul()
        while self.peek("op", "+") or self.peek("op", "-"):
            op = self.take()
            r = self.mul()
            e = e + r if op == "+" else e - r
        return e

    def mul(self):
        e = self.unary()
        while self.peek("op", "*") or self.peek("op", "/"):
            op = self.take()
            r = self.unary()
            e = e * r if op == "*" else e / r
        return e

    def unary(self):
        if self.peek("op", "-"):
            self.take()
            return -self.unary()
        if self.peek("op", "+"):
            self.take()
            return self.unary()
        return self.pow_()

    def pow_(self):
        e = self.atom()
        if self.peek("op", "^"):
            self.take()
            return e ** self.unary()
        return e

    def atom(self):
        if self.peek("num"):
            return sp.Float(self.take())
        if self.peek("op", "("):
            self.take()
            e = self.expr()
            self.take("op", ")")
            return e
        if self.peek("id", "if"):
            return self.expr()
        name = canon(self.take("id"))
        if self.peek("op", "("):
            self.take()
            args = [self.expr()]
            while self.peek("op", ","):
                self.take()
                args.append(self.expr())
            self.take("op", ")")
            if name not in FUNCS:
                raise SyntaxError(f"unsupported function {name}")
            return FUNCS[name](*args)
        if name == "time":
            return self.syms.setdefault("time", sp.Symbol("time"))
        return self.syms.setdefault(name, sp.Symbol(name))


# ---------------------------------------------------------- polarity ------

def operating_points(path: Path, names: list[str],
                     base: dict[str, float] | None = None) -> list[dict[str, float]]:
    """States to sample link signs at: a run with no player and one with
    every lever on, both on top of `base` (--set: e.g. proposals switched on,
    so links that are zero in today's game still get their sign)."""
    tmp = Path(tempfile.mkdtemp(prefix="paramo_render_"))
    shutil.copy(path, tmp / path.name)
    model = pysd.read_xmile(str(tmp / path.name))
    pts: list[dict[str, float]] = []
    stamps = [i / 4 for i in range(0, 24 * 4 + 1)]
    for params in ({**(base or {})}, {**(base or {}), **PLAYER_LEVERS}):
        model.reload()
        res = model.run(params=params, return_timestamps=stamps)
        cols = {canon(c): c for c in res.columns}
        for t, row in res.iterrows():
            p = {n: float(row[cols[n]]) for n in names if n in cols}
            p["time"] = float(t)
            pts.append(p)
    return pts


def sign_of(values: list[float]) -> str:
    vals = [v for v in values if v is not None and math.isfinite(v) and abs(v) > 1e-12]
    if not vals:
        return "0"
    pos, neg = any(v > 0 for v in vals), any(v < 0 for v in vals)
    return "±" if pos and neg else "+" if pos else "-"


def derive_links(vars_: dict[str, Var], pts) -> dict[tuple[str, str], str]:
    """(source, target) -> '+', '-', '±' or '0' for every causal link."""
    links: dict[tuple[str, str], str] = {}
    for v in vars_.values():
        if v.kind == "stock":
            for f in v.inflows:
                links[(f, v.name)] = "+"
            for f in v.outflows:
                links[(f, v.name)] = "-"
            continue  # a stock's <eqn> is its initial value, not a causal input
        syms: dict[str, sp.Symbol] = {}
        expr = Parser(v.eqn, syms).parse()
        for name, sym in syms.items():
            if name == "time" or name not in vars_:
                continue
            d = sp.diff(expr, sym)
            f = sp.lambdify(list(syms.values()), d, modules=["math", {"Heaviside": lambda x, h=0.5: 0.0 if x < 0 else 1.0 if x > 0 else h}])
            vals = []
            for p in pts:
                try:
                    vals.append(float(f(*[p.get(n, 0.0) for n in syms])))
                except (ZeroDivisionError, ValueError, TypeError, OverflowError):
                    vals.append(None)
            inner = sign_of(vals)
            if v.gf is not None:
                # y = gf(eqn): sign is d(eqn)/d(input) times the table's slope.
                table = sign_of([b - a for a, b in zip(v.gf, v.gf[1:])])
                if "±" in (table, inner):
                    inner = "±"
                elif "0" in (table, inner):
                    inner = "0"
                else:
                    inner = "+" if table == inner else "-"
            links[(name, v.name)] = inner
    return links


def drawn_as_one(groups: dict[str, set[str]]) -> dict[str, str]:
    """XMILE groups named "Drawn as one: X": every member maps to node X."""
    out = {}
    for name, members in groups.items():
        if name.lower().startswith("drawn as one:"):
            base = canon(name.split(":", 1)[1])
            for m in members:
                out[m] = base
    return out


def chains(vars_: dict[str, Var]) -> dict[str, str]:
    """Aging chains drawn as one stock: stocks X_1..X_n joined by flows, plus
    an aux X holding their total. Maps every member stock, internal flow and
    the total aux to X. XMILE 1.0 arrays would say this natively; PySD 3.14
    cannot read them (dev-notes/sim-model.md), so the file spells the stages out."""
    groups: dict[str, list[tuple[int, str]]] = {}
    for n, v in vars_.items():
        m = re.fullmatch(r"(.+)_(\d+)", n)
        if v.kind == "stock" and m:
            groups.setdefault(m.group(1), []).append((int(m.group(2)), n))
    out: dict[str, str] = {}
    for base, members in groups.items():
        if len(members) < 2:
            continue
        names = [n for _, n in sorted(members)]
        for a, b in zip(names, names[1:]):
            for f in set(vars_[a].outflows) & set(vars_[b].inflows):
                out[f] = base
        for n in names:
            out[n] = base
        if base in vars_:
            out[base] = base
    return out


def collapse(vars_, links, cmap):
    """Links and kinds with every chain folded to one stock node. Links into
    a chain's internal aging flows are dropped: aging moves cells between
    stages and leaves the total unchanged."""
    members = {n for n in cmap if vars_.get(n) and vars_[n].kind == "stock"}
    outs = {f for m in members for f in vars_[m].outflows}
    ins = {f for m in members for f in vars_[m].inflows}
    # Internal: moves material from one member stock to another (aging).
    internal = {f for f in outs & ins if f in cmap}
    # Boundary flows of a group (planting in, burning out) stand for the
    # group's own inflow/outflow: a link into one becomes a link into the
    # group, signed by the flow's direction.
    boundary_out = {f for f in outs - ins if f in cmap}
    flip = {"+": "-", "-": "+", "±": "±", "0": "0"}
    kinds = {n: v.kind for n, v in vars_.items() if n not in cmap}
    for b in set(cmap.values()):
        kinds[b] = "stock"
    out: dict[tuple[str, str], str] = {}
    for (a, b), s in links.items():
        if b in internal:
            continue
        if b in boundary_out:
            s = flip[s]
        a2, b2 = cmap.get(a, a), cmap.get(b, b)
        if a2 == b2:
            continue
        prev = out.get((a2, b2))
        if prev is None or prev == "0":
            out[(a2, b2)] = s
        elif s not in ("0", prev):
            out[(a2, b2)] = "±"
    return out, kinds


def allocation_links(vars_: dict[str, Var]) -> set[tuple[str, str]]:
    """Links from a total of stocks to a flow that drains one of those stocks
    by its share of the total (douse split between fire stages). The total and
    its parts feed the flow together; alone, either makes a loop that is an
    accounting identity, not feedback."""
    out = set()
    source = {f: s for s, v in vars_.items() if v.kind == "stock" for f in v.outflows}
    for f, y in source.items():
        syms: dict[str, sp.Symbol] = {}
        try:
            expr = Parser(vars_[f].eqn, syms).parse()
        except SyntaxError:
            continue
        # Names in any denominator: a share of a total.
        denom = set()
        for d in expr.atoms(sp.Pow):
            if d.exp.is_number and d.exp < 0:
                denom |= {s.name for s in d.base.free_symbols}
        for a in syms:
            if a not in vars_ or a == y:
                continue
            if a in denom:
                out.add((a, f))
            # Another stock's drain feeding this one: what is left after it.
            # Only when it enters negatively (douse left after the kindling
            # share). A drain that scales this one up is causation: burnout
            # kills the plants on the cells it burns (burnt_* flows).
            elif vars_[a].kind == "flow" and source.get(a) not in (None, y):
                # At 0.5 everywhere: inside every 0-1 switch and share in the model.
                d = sp.diff(expr, syms[a]).subs({s: 0.5 for s in expr.free_symbols})
                if d.is_number and float(d) < 0:
                    out.add((a, f))
    return out


def stage_detours(vars_: dict[str, Var]) -> list[tuple[str, str, str, str]]:
    """(term_a, flow, term_b, total) for a flow moving material from one term
    of a total-of-stocks aux to another (dies_down: flaming -> smouldering,
    both in burning). A loop that goes a -> flow -> b -> total is the loop
    that goes a -> total with an internal hop that leaves the total unchanged."""
    out = []
    for n, v in vars_.items():
        if v.kind != "aux":
            continue
        terms = [canon(t) for t in re.split(r"\s*\+\s*", v.eqn)]
        if len(terms) < 2 or not all(vars_.get(t) and vars_[t].kind == "stock" for t in terms):
            continue
        for a in terms:
            for b in terms:
                for f in set(vars_[a].outflows) & set(vars_[b].inflows):
                    out.append((a, f, b, n))
    return out


def drop_detour_duplicates(loops, detours):
    def rot(nodes):
        k = nodes.index(min(nodes))
        return tuple(nodes[k:] + nodes[:k])
    seen = {rot(lp["nodes"]) for lp in loops}
    keep = []
    for lp in loops:
        nodes, n = lp["nodes"], len(lp["nodes"])
        reduced = list(nodes)
        for a, f, b, total in detours:
            for i in range(n):
                if [nodes[(i + j) % n] for j in range(4)] == [a, f, b, total]:
                    drop = {(i + 1) % n, (i + 2) % n}
                    reduced = [x for j, x in enumerate(nodes) if j not in drop]
        if reduced != nodes and rot(reduced) in seen:
            continue
        keep.append(lp)
    return keep


def find_loops(kinds: dict[str, str], links, max_len: int = 10, skip=frozenset()):
    g = nx.DiGraph()
    for (a, b), s in links.items():
        if s != "0" and (a, b) not in skip:
            g.add_edge(a, b, sign=s)
    stocks = {n for n, k in kinds.items() if k == "stock"}
    loops = []
    for cyc in nx.simple_cycles(g, length_bound=max_len):
        if not stocks.intersection(cyc):
            continue
        signs = [g.edges[a, b]["sign"] for a, b in zip(cyc, cyc[1:] + cyc[:1])]
        kind = "?" if "±" in signs else ("B" if signs.count("-") % 2 else "R")
        # A stock and one of its own flows forming a balancing pair is a
        # first-order drain or goal-seek (burnout, recovery, dryness): every
        # stock-dependent outflow has one. Kept out of the picture. A
        # two-node REINFORCING loop (fire spread) is real structure and stays.
        trivial = len(cyc) == 2 and kind == "B"
        # Rotate so every loop starts at its alphabetically first node: the
        # same cycle then always prints the same way.
        k = cyc.index(min(cyc))
        loops.append({"nodes": cyc[k:] + cyc[:k], "kind": kind, "trivial": trivial})
    # simple_cycles' order is not stable across runs; the tie-break on the
    # node chain keeps the R/B numbering fixed for an unchanged model.
    loops.sort(key=lambda l: (l["trivial"], len(l["nodes"]), l["nodes"]))
    return loops


# ------------------------------------------------------------ drawing -----

INK, MUTED, NEG, AMBER, AMBER_BG, LOOPC, FIRE, PAPER = (
    "#1c231e", "#5a645c", "#b23c1c", "#9a5a08", "#fbe9cc", "#6e3a86", "#b23c1c", "#f6f7f3")


def label(n: str) -> str:
    return n.replace("_", " ")


# ------------------------------------------------------------- tangle -----
# Counted from the geometry actually drawn, so a layout change can be judged
# by number rather than by eye.

def _cross(p1, p2, p3, p4) -> bool:
    """Proper intersection of segments p1p2 and p3p4."""
    def o(a, b, c):
        return (b[0] - a[0]) * (c[1] - a[1]) - (b[1] - a[1]) * (c[0] - a[0])
    d1, d2, d3, d4 = o(p3, p4, p1), o(p3, p4, p2), o(p1, p2, p3), o(p1, p2, p4)
    return d1 * d2 < 0 and d3 * d4 < 0


def _inside(p, shape, pad=0.0) -> bool:
    if shape[0] == "c":
        _, x, y, r = shape
        return math.hypot(p[0] - x, p[1] - y) < r + pad
    _, x0, y0, x1, y1 = shape
    return x0 - pad < p[0] < x1 + pad and y0 - pad < p[1] < y1 + pad


def _poly_hits_box(poly, box) -> bool:
    x0, y0, x1, y1 = box
    if any(x0 < x < x1 and y0 < y < y1 for x, y in poly):
        return True
    edges = [((x0, y0), (x1, y0)), ((x1, y0), (x1, y1)), ((x1, y1), (x0, y1)), ((x0, y1), (x0, y0))]
    return any(_cross(a, b, e0, e1) for a, b in zip(poly, poly[1:]) for e0, e1 in edges)


def tangle(geo) -> dict[str, list[str]]:
    """links: (key, src, dst, polyline). pipes: (name, p0, p1). nodes: key ->
    shape. labels: (owner keys, text, box). Returns problem lists by category."""
    out = {"link x link": [], "link x pipe": [], "link through node": [],
           "label overlap": [], "line through label": []}
    links = geo["links"]
    for i, (k1, a1, b1, p1) in enumerate(links):
        for k2, a2, b2, p2 in links[i + 1:]:
            if {a1, b1} & {a2, b2}:
                continue  # links sharing a node meet there by construction
            if any(_cross(u, v, s, t) for u, v in zip(p1, p1[1:]) for s, t in zip(p2, p2[1:])):
                out["link x link"].append(f"{k1} / {k2}")
        for name, q0, q1 in geo["pipes"]:
            if name in (a1, b1):
                continue
            if any(_cross(u, v, q0, q1) for u, v in zip(p1, p1[1:])):
                out["link x pipe"].append(f"{k1} / pipe {name}")
        for n, shape in geo["nodes"].items():
            if n in (a1, b1):
                continue
            if any(_inside(p, shape, 2) for p in p1):
                out["link through node"].append(f"{k1} / {n}")
    labs = geo["labels"]
    for i, (o1, t1, b1) in enumerate(labs):
        for o2, t2, b2 in labs[i + 1:]:
            if b1[0] < b2[2] and b2[0] < b1[2] and b1[1] < b2[3] and b2[1] < b1[3]:
                out["label overlap"].append(f"'{t1}' / '{t2}'")
        for n, shape in geo["nodes"].items():
            if n in o1:
                continue
            if shape[0] == "c":
                _, x, y, r = shape
                hit = b1[0] - r < x < b1[2] + r and b1[1] - r < y < b1[3] + r
            else:
                hit = b1[0] < shape[3] and shape[1] < b1[2] and b1[1] < shape[4] and shape[2] < b1[3]
            if hit:
                out["label overlap"].append(f"'{t1}' / node {n}")
        for k, a, b, poly in links:
            # A link into a node still counts when it crosses that node's
            # label; only a sign sitting on its own link is exempt.
            if k in o1:
                continue
            if _poly_hits_box(poly, b1):
                out["line through label"].append(f"{k} / '{t1}'")
        for name, q0, q1 in geo["pipes"]:
            if name in o1:
                continue
            if _poly_hits_box([q0, q1], b1):
                out["line through label"].append(f"pipe {name} / '{t1}'")
    return out


def render(vars_, groups, view, links, loops, out: Path, title: str,
           cmap: dict[str, str], kinds: dict[str, str], alloc=frozenset()):
    player = groups.get("Player levers", set())
    stages = {b: sum(1 for n, x in cmap.items() if x == b and vars_[n].kind == "stock")
              for b in set(cmap.values())}
    chain_bases = set(chains(vars_).values())
    W, H = float(view.get("page_width", 1300)), float(view.get("page_height", 820))
    panel = 340
    fig = plt.figure(figsize=((W + panel) / 100, (H + 40) / 100), dpi=150)
    ax = fig.add_axes([0, 0, W / (W + panel), 1])
    ax.set_xlim(0, W)
    ax.set_ylim(H + 40, -40)
    ax.axis("off")
    fig.patch.set_facecolor(PAPER)
    patches, pos = {}, {}
    # Geometry for the tangle count: node shapes, pipe segments, labels.
    geo = {"links": [], "pipes": [], "nodes": {}, "labels": []}
    texts = []  # (owner keys, artist)

    def tag(el):
        return el.tag.split("}")[1]

    # Stocks first so flow pipes can find their ends. XMILE view objects
    # carry optional width/height; 140 x 52 otherwise.
    half: dict[str, tuple[float, float]] = {}
    for el in view:
        n = canon(el.get("name") or "")
        x, y = float(el.get("x", 0)), float(el.get("y", 0))
        if tag(el) == "stock":
            n = cmap.get(n, n)
            fire = n in ("burning", "flaming", "smouldering")
            hw, hh = float(el.get("width", 140)) / 2, float(el.get("height", 52)) / 2
            p = Rectangle((x - hw, y - hh), 2 * hw, 2 * hh, fc="white", ec=FIRE if fire else INK,
                          lw=2.2 if fire else 1.8, zorder=3)
            ax.add_patch(p)
            ax.text(x, y - (6 if n in stages else 0), label(n).capitalize(), ha="center",
                    va="center", fontsize=10.5, fontweight="bold", color=INK, zorder=4)
            if n in stages:
                # One box stands for the whole aging chain.
                ax.text(x, y + 11, f"{stages[n]}-stage delay" if n in chain_bases
                        else f"{stages[n]} species", ha="center", va="center",
                        fontsize=7.2, color=MUTED, zorder=4)
            patches[n], pos[n], half[n] = p, (x, y), (hw, hh)
            geo["nodes"][n] = ("r", x - hw, y - hh, x + hw, y + hh)

    for el in view:
        n = canon(el.get("name") or "")
        x, y = float(el.get("x", 0)), float(el.get("y", 0))
        if tag(el) == "flow":
            pts = [(float(p.get("x")), float(p.get("y"))) for p in el.findall("x:pts/x:pt", NS)]
            (x0, y0), (x1, y1) = pts[0], pts[-1]
            geo["pipes"].append((n, pts[0], pts[-1]))
            for j, (px, py) in enumerate((pts[0], pts[-1])):
                if not any(abs(px - pos[s][0]) <= half[s][0] + 2 and abs(py - pos[s][1]) <= half[s][1] + 2
                           for s in half):
                    ax.add_patch(Circle((px, py), 9, fc=PAPER, ec=MUTED, lw=1, ls=(0, (2, 2)), zorder=2))
                    geo["nodes"][f"cloud:{n}:{j}"] = ("c", px, py, 9)
            ax.add_patch(FancyArrowPatch((x0, y0), (x1, y1), arrowstyle="-|>,head_length=7,head_width=5",
                                         lw=5, color=INK, shrinkA=0, shrinkB=0, zorder=2))
            ax.add_patch(FancyArrowPatch((x0, y0), (x1, y1), arrowstyle="-", lw=2.4, color="white",
                                         shrinkA=0, shrinkB=9, zorder=2.1))
            v = Circle((x, y), 8, fc="white", ec=INK, lw=1.5, zorder=3)
            ax.add_patch(v)
            horiz = abs(x1 - x0) > abs(y1 - y0)
            # A flow's label goes below a horizontal pipe and right of a
            # vertical one unless the view says otherwise (XMILE label_side).
            # On a horizontal pipe it runs from the valve toward the cloud
            # end, so connectors arriving at the valve from above or below
            # miss it.
            side = el.get("label_side") or ("bottom" if horiz else "right")
            dx, dy, ha = {"bottom": (0, 17, "center"), "top": (0, -17, "center"),
                          "right": (12, 0, "left"), "left": (-12, 0, "right")}[side]
            if horiz and side in ("top", "bottom"):
                cloud_end = [p for p in (pts[0], pts[-1])
                             if not any(abs(p[0] - pos[s][0]) <= half[s][0] + 2
                                        and abs(p[1] - pos[s][1]) <= half[s][1] + 2 for s in half)]
                if len(cloud_end) == 1:
                    right = cloud_end[0][0] > x
                    dx, ha = (6, "left") if right else (-6, "right")
            t = ax.text(x + dx, y + dy, label(n), fontsize=7.5,
                        color=MUTED, ha=ha, va="center", zorder=4)
            texts.append(({n}, t))
            patches[n], pos[n] = v, (x, y)
            geo["nodes"][n] = ("c", x, y, 8)
        elif tag(el) == "aux":
            if n in cmap:
                continue  # a chain's total is drawn as the chain's box
            lever = n in player
            p = Circle((x, y), 7, fc=AMBER if lever else "white", ec=AMBER if lever else MUTED,
                       lw=1.4, zorder=3)
            ax.add_patch(p)
            side = el.get("label_side") or "bottom"
            dx, dy, ha = {"bottom": (0, 17, "center"), "top": (0, -17, "center"),
                          "right": (12, 0, "left"), "left": (-12, 0, "right")}[side]
            t = ax.text(x + dx, y + dy, label(n), fontsize=7.8, ha=ha, va="center", zorder=4,
                        color=AMBER if lever else INK, fontweight="bold" if lever else "normal",
                        bbox=dict(boxstyle="round,pad=0.25", fc=AMBER_BG if lever else PAPER, ec="none", alpha=0.9))
            texts.append(({n}, t))
            patches[n], pos[n] = p, (x, y)
            geo["nodes"][n] = ("c", x, y, 7)

    # Aliases: a second, grey copy of a variable so a connector does not have
    # to cross the whole diagram (XMILE view <alias uid><of>name</of>).
    alias_of: dict[str, str] = {}
    for el in view:
        if tag(el) != "alias":
            continue
        key, of = "@" + el.get("uid"), canon(el.findtext("x:of", "", NS))
        x, y = float(el.get("x")), float(el.get("y"))
        p = Circle((x, y), 6, fc=PAPER, ec=MUTED, lw=1.1, ls=(0, (2, 1.5)), zorder=3)
        ax.add_patch(p)
        side = el.get("label_side") or "bottom"
        dx, dy, ha = {"bottom": (0, 15, "center"), "top": (0, -15, "center"),
                      "right": (11, 0, "left"), "left": (-11, 0, "right")}[side]
        t = ax.text(x + dx, y + dy, label(of), fontsize=7.2, ha=ha, va="center", color=MUTED,
                    style="italic", zorder=4)
        texts.append(({key}, t))
        patches[key], pos[key], alias_of[key] = p, (x, y), of
        geo["nodes"][key] = ("c", x, y, 6)

    # A faint dotted tie from each alias back to its original, under
    # everything else, so a reader can see which node a copy stands for.
    # Not a causal link: left out of the tangle count.
    for key, of in alias_of.items():
        src = cmap.get(of, of)
        if src in pos:
            ax.plot([pos[src][0], pos[key][0]], [pos[src][1], pos[key][1]], color=MUTED,
                    lw=0.7, ls=(0, (1, 3)), alpha=0.45, zorder=0.5)

    drawn = {n for n in pos if not n.startswith("@")} | set(alias_of.values())
    lint = []
    def ends(el):
        """(source var, drawn source key, target var). A connector may leave
        from an alias (<from><alias uid=".."/></from>)."""
        fr = el.find("x:from", NS)
        al = fr.find("x:alias", NS)
        b = canon(el.findtext("x:to", "", NS))
        b = cmap.get(b, b)
        if al is not None:
            key = "@" + al.get("uid")
            return alias_of.get(key, "?"), key, b
        a = canon(fr.text or "")
        a = cmap.get(a, a)
        return a, a, b

    for el in (el for el in view if tag(el) == "connector"):
        a, ka, b = ends(el)
        kb = b
        s = links.get((a, b))
        if s is None:
            lint.append(f"ERROR connector {a} -> {b} has no equation behind it")
            continue
        if ka not in patches or kb not in patches:
            lint.append(f"ERROR connector {a} -> {b} names an undrawn variable")
            continue
        col = NEG if s == "-" else MUTED if s in ("±", "0") else INK
        arr = FancyArrowPatch(pos[ka], pos[kb], patchA=patches[ka], patchB=patches[kb],
                              connectionstyle="arc3,rad=0.15", arrowstyle="-|>,head_length=5,head_width=3",
                              lw=0.9, color=col, ls="--" if s in ("±", "0") else "-", zorder=1.5,
                              shrinkA=2, shrinkB=3)
        ax.add_patch(arr)
        # The sign sits on the drawn curve, 78% of the way to the head. arc3
        # is a quadratic Bezier whose control point is mid + rad * (dy, -dx)
        # in display space; with y flipped and equal x/y scale that is
        # mid + rad * (-dy, dx) in data space.
        (xa, ya), (xb, yb) = pos[ka], pos[kb]
        cx, cy = (xa + xb) / 2 - 0.15 * (yb - ya), (ya + yb) / 2 + 0.15 * (xb - xa)
        def bez(t):
            return ((1 - t) ** 2 * xa + 2 * (1 - t) * t * cx + t * t * xb,
                    (1 - t) ** 2 * ya + 2 * (1 - t) * t * cy + t * t * yb)
        sx, sy = bez(0.78)
        st = ax.text(sx, sy, {"-": "−"}.get(s, s), fontsize=9.5,
                     fontweight="bold", color=col, ha="center", va="center", zorder=5,
                     bbox=dict(boxstyle="circle,pad=0.05", fc=PAPER, ec="none"))
        lk = f"{a}->{b}"
        texts.append(({lk, ka, kb}, st))
        # The drawn part of the curve: drop the ends hidden under the source
        # and target shapes.
        sa, sb = geo["nodes"].get(ka), geo["nodes"].get(kb)
        poly = [q for q in (bez(i / 60) for i in range(61))
                if not (sa and _inside(q, sa, 3)) and not (sb and _inside(q, sb, 3))]
        geo["links"].append((lk, ka, kb, poly))
    for (a, b), s in links.items():
        if (a, b) in alloc:
            continue
        if a in drawn and b in drawn and kinds[b] != "stock" and s != "0":
            if not any(ends(el)[0] == a and ends(el)[2] == b
                       for el in view if tag(el) == "connector"):
                lint.append(f"missing connector {a} -> {b} ({s})")

    # Loop markers: nontrivial loops, one marker per distinct drawn-node set.
    shown, seen = [], set()
    for lp in loops:
        if lp["trivial"]:
            continue
        on = [n for n in lp["nodes"] if n in pos]
        key = frozenset(on)
        if len(on) < 2 or key in seen:
            continue
        seen.add(key)
        shown.append(lp)
    counts = {"R": 0, "B": 0, "?": 0}
    for lp in shown:
        counts[lp["kind"]] += 1
        lp["id"] = f"{lp['kind']}{counts[lp['kind']]}"
    # Label boxes in data units, from the renderer's own text extents.
    inv = ax.transData.inverted()
    rend = fig.canvas.get_renderer()

    def boxes():
        for owner, t in texts:
            (x0, y0), (x1, y1) = inv.transform(t.get_window_extent(rend).get_points())
            yield owner, t.get_text(), (min(x0, x1), min(y0, y1), max(x0, x1), max(y0, y1))
    label_boxes = [b for _, _, b in boxes()]
    line_pts = [q for *_, poly in geo["links"] for q in poly]
    for _, (ax0, ay0), (ax1, ay1) in geo["pipes"]:
        line_pts += [(ax0 + (ax1 - ax0) * i / 20, ay0 + (ay1 - ay0) * i / 20) for i in range(21)]

    def clear(cx, cy, r=13):
        if not (r < cx < W - r and r - 40 < cy < H + 40 - r):
            return False
        for shape in geo["nodes"].values():
            if _inside((cx, cy), shape, r + 6):
                return False
        if any(b[0] - r - 2 < cx < b[2] + r + 2 and b[1] - r - 2 < cy < b[3] + r + 2 for b in label_boxes):
            return False
        return all(math.hypot(cx - x, cy - y) > r + 3 for x, y in line_pts)

    for lp in shown[:8]:
        on = [pos[n] for n in lp["nodes"] if n in pos]
        cx0, cy0 = sum(p[0] for p in on) / len(on), sum(p[1] for p in on) / len(on)
        # Walk a spiral out from the loop's centroid to the first spot clear of
        # every node, label, line and earlier marker.
        cx, cy = cx0, cy0
        for k in range(1500):
            ang, r = k * 0.9, 3 * math.sqrt(k)
            cx, cy = cx0 + r * math.cos(ang), cy0 + r * math.sin(ang)
            if clear(cx, cy):
                break
        geo["nodes"]["loop:" + lp["id"]] = ("c", cx, cy, 13)
        ax.add_patch(Circle((cx, cy), 13, fc="white", ec=LOOPC, lw=1.4, zorder=6))
        ax.text(cx, cy, lp["id"], color=LOOPC, fontsize=8, fontweight="bold", ha="center", va="center", zorder=7)

    # Side panel: legend and loop list.
    px = fig.add_axes([W / (W + panel), 0, panel / (W + panel), 1])
    px.axis("off")
    px.set_xlim(0, 1)
    px.set_ylim(1, 0)
    y = 0.035
    px.text(0.04, y, title, fontsize=11, fontweight="bold", color=INK, va="top")
    y += 0.05

    # Shapes: each glyph is drawn the same way the diagram draws it. The panel
    # is 3 in wide and 8.6 in tall in axes units, so circles are Ellipses
    # scaled per axis to stay round.
    pw, ph = panel / 100, (H + 40) / 100

    def disc(cx, cy, r_px, **kw):
        return Ellipse((cx, cy), 2 * r_px / 100 / pw, 2 * r_px / 100 / ph, **kw)

    gx0, gx1, tx = 0.04, 0.22, 0.26
    px.text(0.04, y, "Shapes", fontsize=9, fontweight="bold", color=INK, va="top")
    y += 0.03
    rows = [
        ("stock", "stock: accumulates over time"),
        ("flow", "flow: rate into or out of a stock;\nthe circle on the pipe is its valve"),
        ("cloud", "cloud: source or sink outside\nthe model"),
        ("aux", "auxiliary: computed from other\nvariables, or a constant"),
        ("lever", "player lever (0 in the default run)"),
        ("alias", "alias: second copy of a variable, so a\nlink need not cross the page; the faint\ndotted line leads back to the original"),
        ("link", "connector: causal link, sign\nprinted near its head"),
        ("loop", "feedback loop, listed below"),
    ]
    for kind, txt in rows:
        cy = y + 0.008
        if kind == "stock":
            px.add_patch(Rectangle((gx0, cy - 0.011), gx1 - gx0, 0.022, fc="white", ec=INK, lw=1.6))
        elif kind == "flow":
            px.add_patch(FancyArrowPatch((gx0, cy), (gx1, cy), arrowstyle="-|>,head_length=6,head_width=4",
                                         lw=4.5, color=INK, shrinkA=0, shrinkB=0))
            px.add_patch(FancyArrowPatch((gx0, cy), (gx1, cy), arrowstyle="-", lw=2, color="white",
                                         shrinkA=0, shrinkB=8))
            px.add_patch(disc(gx0 + 0.4 * (gx1 - gx0), cy, 7, fc="white", ec=INK, lw=1.4, zorder=3))
        elif kind == "cloud":
            px.add_patch(disc((gx0 + gx1) / 2, cy, 9, fc=PAPER, ec=MUTED, lw=1, ls=(0, (2, 2))))
        elif kind == "aux":
            px.add_patch(disc((gx0 + gx1) / 2, cy, 7, fc="white", ec=MUTED, lw=1.4))
        elif kind == "lever":
            px.add_patch(disc((gx0 + gx1) / 2, cy, 7, fc=AMBER, ec=AMBER, lw=1.4))
        elif kind == "alias":
            px.add_patch(disc((gx0 + gx1) / 2, cy, 6, fc=PAPER, ec=MUTED, lw=1.1, ls=(0, (2, 1.5))))
        elif kind == "link":
            px.add_patch(FancyArrowPatch((gx0, cy + 0.004), (gx1, cy), connectionstyle="arc3,rad=0.4",
                                         arrowstyle="-|>,head_length=5,head_width=3", lw=0.9, color=INK))
        elif kind == "loop":
            px.add_patch(disc((gx0 + gx1) / 2, cy, 13, fc="white", ec=LOOPC, lw=1.4))
            px.text((gx0 + gx1) / 2, cy, "B1", color=LOOPC, fontsize=8, fontweight="bold",
                    ha="center", va="center")
        lines = txt.count("\n") + 1
        px.text(tx, cy, txt, fontsize=7.6, color=AMBER if kind == "lever" else INK,
                va="center", linespacing=1.3)
        y += 0.018 + 0.012 * lines

    y += 0.01
    px.text(0.04, y, "Link signs", fontsize=9, fontweight="bold", color=INK, va="top")
    y += 0.03
    for txt, col in (("+  same direction", INK), ("−  opposite direction", NEG),
                     ("±  sign varies with state (dashed)", MUTED),
                     ("0  gate: no effect at any sampled state", MUTED)):
        px.text(0.04, y, txt, fontsize=8.5, color=col, va="top")
        y += 0.026
    px.text(0.04, y, "Signs: d(target)/d(source) sampled\nover two PySD runs. Loops: all\ncycles through a stock, length ≤ 10.",
            fontsize=7.5, color=MUTED, va="top", linespacing=1.4)
    y += 0.07
    px.text(0.04, y, f"Feedback loops ({len(shown)}; drains omitted)", fontsize=9, fontweight="bold", color=LOOPC, va="top")
    y += 0.03
    for i, lp in enumerate(shown):
        chain = "\n".join(textwrap.wrap(" → ".join(label(n) for n in lp["nodes"] + lp["nodes"][:1]), 54))
        lines = chain.count("\n") + 1
        if y + 0.012 * lines > 0.985:
            px.text(0.04, y, f"+{len(shown) - i} more: run with --report", fontsize=7, color=MUTED, va="top")
            break
        px.text(0.04, y, f"{lp['id']}", fontsize=7.5, fontweight="bold", color=LOOPC, va="top")
        px.text(0.13, y, chain, fontsize=6.6, color=INK, va="top", linespacing=1.25)
        y += 0.008 + 0.0125 * lines

    out.mkdir(parents=True, exist_ok=True)
    for ext in ("png", "svg"):
        fig.savefig(out / f"paramo_sim.{ext}", facecolor=PAPER)
    geo["labels"] = list(boxes())
    plt.close(fig)
    return shown, lint, tangle(geo)


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--model", default=str(MODEL))
    ap.add_argument("--out", default=str(ROOT / "preview_out"))
    ap.add_argument("--report", action="store_true", help="print every derived link sign")
    ap.add_argument("--tangle", action="store_true", help="list every crossing and overlap")
    ap.add_argument("--set", action="append", default=[], metavar="NAME=VALUE",
                    help="constants for the sign-sampling runs (e.g. switch proposals on)")
    a = ap.parse_args()
    path = Path(a.model)
    vars_, groups, view = load_model(path)
    if view is None:
        print("model has no <view>", file=sys.stderr)
        return 1
    base = {k: float(v) for k, v in (s.split("=", 1) for s in a.set)}
    pts = operating_points(path, list(vars_), base)
    cmap = {**chains(vars_), **drawn_as_one(groups)}
    links, kinds = collapse(vars_, derive_links(vars_, pts), cmap)
    alloc = {(cmap.get(x, x), cmap.get(y, y)) for x, y in allocation_links(vars_)}
    loops = drop_detour_duplicates(find_loops(kinds, links, skip=alloc), stage_detours(vars_))
    shown, lint, tang = render(vars_, groups, view, links, loops, Path(a.out),
                               f"Paramo run: {path.name}", cmap, kinds, alloc)
    if a.report:
        for (s, t), sign in sorted(links.items(), key=lambda kv: kv[0][1]):
            print(f"{sign:>2}  {s} -> {t}")
    for lp in shown:
        print(f"{lp['id']:>4}  " + " -> ".join(lp["nodes"] + lp["nodes"][:1]))
    for line in lint:
        print(line)
    print("tangle: " + ", ".join(f"{k} {len(v)}" for k, v in tang.items())
          + f"  (total {sum(len(v) for v in tang.values())})")
    if a.tangle:
        for k, v in tang.items():
            for item in v:
                print(f"  {k}: {item}")
    print(f"wrote {Path(a.out) / 'paramo_sim.png'} and .svg")
    return 1 if any(l.startswith("ERROR") for l in lint) else 0


if __name__ == "__main__":
    sys.exit(main())
