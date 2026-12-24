# /// script
# requires-python = "==3.13.*"
# dependencies = ["pysd==3.14.0", "sympy==1.13.3", "networkx==3.4.2", "matplotlib==3.9.2", "numpy"]
# ///
"""A reviewer's map of design/paramo_sim.xmile: 13 concepts instead of 120
variables, player inputs as amber tabs on the concept they act on, the run's
losses as green tabs under the concepts that feed them, and a card per
feedback loop that lights its path on the map.

    uv run scripts/tools/sim/review_map.py [--set NAME=VALUE ...] [--print]
        -> preview_out/paramo_review.html (template: review_map_template.html)

The --set used for the published map is in dev-notes/sim-model.md; with no
--set the proposal links are zero and their loops are missing.

Nothing is hand-drawn except where the boxes sit. Links and their signs come
from render_xmile.py (sympy derivatives sampled on two PySD runs). A concept
groups model variables; the link between two concepts is every derived path
from one concept's representative variable to the other's that stays inside
the two concepts, and its sign is the product along the path (± when paths
disagree). Loops are render_xmile's loops on the full model, re-labelled by
concept, so their R/B type is exact, not re-derived from the grouping.
"""
from __future__ import annotations

import argparse
import html
import math
import sys
from pathlib import Path

import networkx as nx

sys.path.insert(0, str(Path(__file__).resolve().parent))
import render_xmile as rx  # noqa: E402

# --- concepts -----------------------------------------------------------------
# name -> (representative variable, members, kind). kind: stock | aux | input |
# output | exo. Members are canonical (lower-case) model names.
CONCEPTS: dict[str, tuple[str, list[str], str]] = {
    "Rain": ("rain", ["rain", "day_rain", "prev_day_rain", "rain_extinguish_rate", "regrowth_rate"],
             "exo"),
    "Dryness": ("dryness", ["dryness", "dryness_change", "dryness_equilibrium",
                            "dryness_spread_factor", "ignition_multiplier"], "stock"),
    "Fire": ("burning", ["burning", "kindling", "flaming", "smouldering", "catches",
                         "dies_down", "spread", "offspring_per_fire", "ignition",
                         "ignition_attempts", "rain_out_kindling", "rain_out_flaming",
                         "rain_out_smouldering", "rain_out", "p_neighbour_catches"],
             "stock"),
    "Burn scars": ("charred", ["charred", "burnout", "repaint"], "stock"),
    "Fuel": ("fuel", ["fuel", "fuel_fraction", "fuel_cover"], "aux"),
    "Grass damage": ("deficit", ["deficit", "burn_damage", "trample_damage", "recovery",
                                 "grass_frac"], "stock"),
    "Trails": ("trail", ["trail", "trail_wear", "trail_regrow"], "stock"),
    "Flora": ("flora", ["flora", "flora_water_points", "flora_fire_points", "flora_appeal_points",
                        "flora_spread_factor", "flora_fog_water", "flora_appeal_factor"], "stock"),
    "Fences": ("fences", ["fences", "fence_building", "firebreak_share"], "stock"),
    "Water": ("water", ["water", "water_income", "water_spending"], "stock"),
    "Tokens": ("tokens", ["tokens", "visitor_income", "player_spending", "plant_affordable"], "stock"),
    "Appeal": ("appeal", ["appeal"], "aux"),
    "Visitors": ("visitors_per_day", ["visitors_per_day", "walkers_per_day"], "aux"),
    "Dousing": ("player_douse", ["player_douse", "douse_kindling", "douse_flaming",
                                 "douse_smouldering"], "aux"),
    # Player inputs: what the player decides.
    "Douse": ("player_douse_per_day", ["player_douse_per_day", "player_response_seconds"], "input"),
    "Plant": ("player_plant_per_day", ["player_plant_per_day", "plant_share_espeletia",
                                       "plant_share_hypericum"], "input"),
    "Build fences": ("player_fence_per_day", ["player_fence_per_day", "token_spend_days"], "input"),
    "Buy unlocks": ("player_unlock_tokens_per_day", ["player_unlock_tokens_per_day"], "input"),
    "Walk": ("player_walk_steps_per_day", ["player_walk_steps_per_day"], "input"),
    # Outcome.
    "Grass loss": ("grass_loss", ["grass_loss"], "output"),
    "Flora loss": ("flora_loss", ["flora_loss", "flora_species_present"], "output"),
    "Water loss": ("water_loss", ["water_loss", "flora_water_points_start"], "output"),
    "Fertile loss": ("fertile_loss", ["fertile_loss", "bare_cells"], "output"),
    "Loss index": ("loss_index", ["loss_index"], "output"),
}

def _prod(signs) -> str:
    return "±" if "±" in signs else ("-" if list(signs).count("-") % 2 else "+")


def concept_links(links: dict[tuple[str, str], str], cmap: dict[str, str], drains=frozenset()):
    """Signed links between concepts. A concept is the sum of its parts, so a
    link from any member of C1 counts as a link from C1; its effect on C2 is
    the boundary link's sign times the path from where it lands to C2's
    representative, inside C2 (+ if it lands on the representative). All
    boundary links agreeing gives that sign, else ±."""
    member = member_signs(links, cmap)
    found: dict[tuple[str, str], set[str]] = {}
    for (a, b), s in links.items():
        if s == "0" or a not in cmap or b not in cmap or cmap[a] == cmap[b]:
            continue
        if (a, b) in drains:
            continue  # a flow emptying its own source stock: part of the flow, not a link
        if CONCEPTS[cmap[a]][2] == "input" and a != CONCEPTS[cmap[a]][0] and a not in MEMBER_SIGN:
            continue  # an input's secondary setting (a species share, a spending pace)
        found.setdefault((cmap[a], cmap[b]), set()).add(_prod([member[a], s, member[b]]))
    return {k: (v.pop() if len(v) == 1 else "±") for k, v in found.items()}


def member_signs(links, cmap) -> dict[str, str]:
    """How each member moves with its concept: the sign of the shortest path
    inside the concept from it to the representative (a flow filling the
    stock, a stage adding to the total), else from the representative to it
    (a value derived from the stock), else + (a part of the whole)."""
    g = nx.DiGraph()
    for (a, b), s in links.items():
        if s != "0":
            g.add_edge(a, b, sign=s)
    out = {}
    for c, (rep, members, _) in CONCEPTS.items():
        sub = g.subgraph(set(members) & set(g.nodes))
        for m in members:
            sign = "+"
            if m != rep and m in sub and rep in sub:
                for src, dst in ((m, rep), (rep, m)):
                    if nx.has_path(sub, src, dst):
                        p = nx.shortest_path(sub, src, dst)
                        sign = _prod([sub.edges[x, y]["sign"] for x, y in zip(p, p[1:])])
                        break
            out[m] = MEMBER_SIGN.get(m, sign)
    return out


def concept_loops(loops, links, cmap):
    """Each model loop as a concept chain. The sign on C1 -> C2 is the
    boundary link times the links inside C2 up to the next boundary, so the
    product round the chain is the model loop's own sign."""
    seen, out, compound = set(), [], []
    member = member_signs(links, cmap)
    for lp in loops:
        if lp.get("trivial"):
            continue
        nodes = lp["nodes"]
        n = len(nodes)
        if any(v not in cmap for v in nodes):
            continue
        cs = [cmap[v] for v in nodes]
        if len(set(cs)) == 1:
            out.append({"kind": lp["kind"], "chain": [cs[0]], "signs": [], "inner": True,
                        "model": nodes})
            continue
        # Rotate so the first link crosses a boundary.
        k = next(i for i in range(n) if cs[i] != cs[(i + 1) % n])
        nodes, cs = nodes[k:] + nodes[:k], cs[k:] + cs[:k]
        chain, signs = [], []
        for i in range(n):
            a, b = nodes[i], nodes[(i + 1) % n]
            if cs[i] != cmap[b]:
                chain.append(cs[i])
                signs.append(_prod([member[a], links[(a, b)], member[b]]))
        # chain[i] -> chain[i+1] carries signs[i]. The product can differ from
        # the model loop's sign when a concept's members move against each
        # other inside the loop; such loops are flagged, not re-typed.
        exact = _prod(signs) == ("-" if lp["kind"] == "B" else "+") or lp["kind"] == "?"
        if len(set(chain)) < len(chain):
            compound.append({"kind": lp["kind"], "chain": chain, "model": nodes})
            continue  # passes one concept twice: a composition of simpler loops
        r = min(range(len(chain)), key=lambda i: chain[i:] + chain[:i])
        key = tuple(chain[r:] + chain[:r]), tuple(signs[r:] + signs[:r])
        if key in seen:
            continue  # two model paths through the same concepts: one loop to a reviewer
        seen.add(key)
        out.append({"kind": lp["kind"], "chain": list(key[0]), "signs": list(key[1]),
                    "inner": False, "model": nodes, "exact": exact})
    return out, compound

# Members that move against their concept, where no derived path says so: a
# longer response time is less dousing effort.
MEMBER_SIGN = {"player_response_seconds": "-"}

# What stays off the canvas so the map can be drawn flat (zero crossings):
TAG_SOURCES = {"Rain"}  # a hub: a line inside every concept it drives
TAG_EDGES = {("Tokens", "Flora"): "planting needs tokens"}  # a cost, said on the Plant input
INPUT_ON = {  # a player input is a tab on the concept it acts on
    "Douse": "Dousing", "Plant": "Flora", "Build fences": "Fences",
    "Buy unlocks": "Tokens", "Walk": "Grass damage",
}
INPUT_NOTES = {
    "Douse": "how many fires a day, and how fast the player walks to them; 1 water a cell",
    "Plant": "how many a day and which species; 1 token and 1 water a plant",
    "Build fences": "how many tiles a day, up to what tokens allow",
    "Buy unlocks": "tokens a day on shop unlocks (8 to 30 each)",
    "Walk": "the player's own steps; each tramples like a tenth of a visitor's",
}
LOSS_NOTES = {
    "Grass loss": "vegetation missing on the starting grass, fenced cells included",
    "Flora loss": "each species' share of its starting plants lost, averaged over species",
    "Water loss": "fog and rain capture of the living plants lost, frailejones weighted 2",
    "Fertile loss": "land that cannot grow now: burn scars, bare trails, fenced cells",
}

# Box centres in the map's 1180 x 840 frame; from --search, then checked.
POS: dict[str, tuple[float, float]] = {}

NODE_W, NODE_H, TAB_H = 156, 50, 24
IN_TABS: dict[str, list[str]] = {}
OUT_TABS: dict[str, list[tuple[str, str]]] = {}


def concept_of() -> dict[str, str]:
    return {v: c for c, (_, members, _) in CONCEPTS.items() for v in members}


def drawn(clinks):
    """Concept links split into canvas edges, rain lines, input tabs, loss tabs."""
    edges, rain, ins, outs = {}, {}, {}, {}
    for (c1, c2), s in clinks.items():
        k1, k2 = CONCEPTS[c1][2], CONCEPTS[c2][2]
        if c1 in TAG_SOURCES:
            rain[c2] = s
        elif k1 == "input":
            if INPUT_ON.get(c1) == c2:
                ins.setdefault(c2, []).append(c1)
        elif k2 == "output":
            if c2 != "Loss index" and k1 != "output":
                outs.setdefault(c1, []).append((c2, s))
        elif (c1, c2) not in TAG_EDGES and k1 != "output":
            edges[(c1, c2)] = s
    return edges, rain, ins, outs


# --- geometry -----------------------------------------------------------------

def ext_box(c, pos=None):
    x, y = (pos or POS)[c]
    top = y - NODE_H / 2 - (TAB_H if c in IN_TABS else 0)
    bot = y + NODE_H / 2 + (TAB_H if c in OUT_TABS else 0)
    return x - NODE_W / 2, top, x + NODE_W / 2, bot


# Links drawn as a curve: sorted concept pair -> sideways offset of the curve's
# middle, px, positive to the left of the alphabetically first -> second.
BEND: dict[tuple[str, str], float] = {}


def edge_pts(c1, c2, pos=None, bend=None):
    """Polyline between the two concepts' outer boxes (tabs included): a
    straight segment, or a quadratic curve sampled where BEND says."""
    pos = pos or POS
    bend = BEND if bend is None else bend
    (x1, y1), (x2, y2) = pos[c1], pos[c2]
    key = tuple(sorted((c1, c2)))
    b = bend.get(key, 0.0) * (1 if key == (c1, c2) else -1)
    dx, dy = x2 - x1, y2 - y1
    L = math.hypot(dx, dy) or 1
    # control point twice the wanted apex offset, so the curve's middle sits at b
    cx, cy = (x1 + x2) / 2 - dy / L * 2 * b, (y1 + y2) / 2 + dx / L * 2 * b
    n = 40 if b else 1
    pts = [((1 - t) ** 2 * x1 + 2 * (1 - t) * t * cx + t * t * x2,
            (1 - t) ** 2 * y1 + 2 * (1 - t) * t * cy + t * t * y2)
           for t in (i / n for i in range(n + 1))]

    def inside(p, c):
        x0, y0, x1_, y1_ = ext_box(c, pos)
        return x0 - 5 <= p[0] <= x1_ + 5 and y0 - 5 <= p[1] <= y1_ + 5

    def clip(a, o, c):  # a inside the box, o outside: bisect to the border
        for _ in range(30):
            m = ((a[0] + o[0]) / 2, (a[1] + o[1]) / 2)
            a, o = (m, o) if inside(m, c) else (a, m)
        return o
    i = next((k for k in range(1, len(pts)) if not inside(pts[k], c1)), None)
    j = next((k for k in range(len(pts) - 2, -1, -1) if not inside(pts[k], c2)), None)
    if i is None or j is None or j < i - 1:  # the boxes overlap: nothing to clip to
        return [pts[0], pts[-1]]
    if j == i - 1:  # straight: one segment, clipped at both ends
        return [clip(pts[i - 1], pts[i], c1), clip(pts[j + 1], pts[j], c2)]
    return [clip(pts[i - 1], pts[i], c1)] + pts[i:j + 1] + [clip(pts[j + 1], pts[j], c2)]


def tangle(edges, pos=None, bend=None):
    """Crossing edges and edges through another concept's box."""
    und = sorted({tuple(sorted(e)) for e in edges})
    segs = [(e, edge_pts(*e, pos=pos, bend=bend)) for e in und]
    cross, thru = [], []
    for i in range(len(segs)):
        for j in range(i + 1, len(segs)):
            (e1, q1), (e2, q2) = segs[i], segs[j]
            if not set(e1) & set(e2) and any(rx._cross(a, b, c, d) for a, b in zip(q1, q1[1:])
                                             for c, d in zip(q2, q2[1:])):
                cross.append(f"{e1[0]}-{e1[1]} x {e2[0]}-{e2[1]}")
    nodes = {n for e in und for n in e}
    for e, q in segs:
        for c in nodes - set(e):
            x0, y0, x1, y1 = ext_box(c, pos)
            if rx._poly_hits_box(q, (x0 - 6, y0 - 6, x1 + 6, y1 + 6)):
                thru.append(f"{e[0]}-{e[1]} through {c}")
    return cross, thru


def tutte_layouts(edges, W=1060, H=700, x0=80, y0=60):
    """Barycentric (Tutte) drawings of the edges' graph minus the fewest edges
    that make it planar, one per face used as the outer polygon. Each is
    planar by construction for a 3-connected graph; box sizes can still make
    a link graze a box, so each comes back with its tangle count."""
    import itertools
    import numpy as np
    und = sorted({tuple(sorted(e)) for e in edges})
    g = nx.Graph(und)
    dropped = []
    if not nx.check_planarity(g)[0]:
        for e in und:
            if nx.check_planarity(nx.Graph([x for x in und if x != e]))[0]:
                dropped = [e]
                break
    h = nx.Graph([x for x in und if x not in dropped])
    _, emb = nx.check_planarity(h)
    faces, seen = [], set()
    for u, v in emb.edges():
        if (u, v) not in seen:
            faces.append(emb.traverse_face(u, v, mark_half_edges=seen))
    out = []
    nodes = sorted(h)
    idx = {n: i for i, n in enumerate(nodes)}
    for face in faces:
        if len(face) < 3:
            continue
        k = len(face)
        fixed = {}
        for i, n in enumerate(face):  # outer polygon on an ellipse filling the frame
            a = 2 * math.pi * i / k - math.pi / 2
            fixed[n] = (x0 + W / 2 + W / 2 * math.cos(a), y0 + H / 2 + H / 2 * math.sin(a))
        A = np.zeros((len(nodes), len(nodes)))
        bx, by = np.zeros(len(nodes)), np.zeros(len(nodes))
        for n in nodes:
            i = idx[n]
            if n in fixed:
                A[i, i] = 1
                bx[i], by[i] = fixed[n]
                continue
            nb = list(h.neighbors(n))
            A[i, i] = len(nb)
            for m in nb:
                A[i, idx[m]] -= 1
        xs, ys = np.linalg.solve(A, bx), np.linalg.solve(A, by)
        pos = {n: (float(xs[idx[n]]), float(ys[idx[n]])) for n in nodes}
        c, t = tangle(edges, pos)
        out.append((len(c) * 10 + len(t) * 30, face, pos, c, t, dropped))
    return sorted(out, key=lambda r: r[0])


GRID_X = (100, 330, 560, 790, 1020)
GRID_Y = (60, 190, 320, 450, 580, 710)


def search_layout(edges, iters: int, seed: int = 0):
    import random
    rnd = random.Random(seed)
    nodes = sorted({n for e in edges for n in e})
    slots = [(x, y) for x in GRID_X for y in GRID_Y]
    pos = dict(zip(nodes, rnd.sample(slots, len(nodes))))

    def cost(p):
        c, t = tangle(edges, p)
        return 10 * len(c) + 30 * len(t) + 0.01 * sum(math.dist(p[a], p[b]) for a, b in edges)
    cur = cost(pos)
    best = (cur, dict(pos))
    temp = 60.0
    for _ in range(iters):
        c = rnd.choice(nodes)
        s = rnd.choice(slots)
        new = dict(pos)
        other = next((k for k, v in new.items() if v == s), None)
        if other:
            new[other] = new[c]
        new[c] = s
        k = cost(new)
        if k < cur or rnd.random() < math.exp((cur - k) / temp):
            pos, cur = new, k
            if k < best[0]:
                best = (k, dict(new))
        temp = max(temp * 0.9997, 0.3)
    return best


# --- drawing ------------------------------------------------------------------

def esc(s: str) -> str:
    return html.escape(s, quote=True)


def svg_map(edges, rain):
    W, H = 1130, 790
    p = [f'<svg class="map" viewBox="-10 0 {W} {H}" role="img" aria-label="Concept map of the '
         f'run model: player inputs as amber tabs, losses as green tabs, feedback links as arrows.">',
         '<defs><marker id="ah" viewBox="0 0 10 10" refX="9" refY="5" markerWidth="8" '
         'markerHeight="8" orient="auto-start-reverse"><path d="M0,0 L10,5 L0,10 z" '
         'fill="context-stroke"/></marker></defs>']
    for (c1, c2), s in sorted(edges.items()):
        q = edge_pts(c1, c2)
        off = 7 if (c2, c1) in edges else 0  # a two-way pair: each arrow on its own side
        lens = [math.dist(a, b) for a, b in zip(q, q[1:])]

        def at(f):  # point and unit normal at fraction f of the length
            d = f * sum(lens)
            for (a, b), l in zip(zip(q, q[1:]), lens):
                if d <= l or b == q[-1]:
                    t = d / l if l else 0
                    nx_, ny_ = -(b[1] - a[1]) / (l or 1), (b[0] - a[0]) / (l or 1)
                    return a[0] + (b[0] - a[0]) * t, a[1] + (b[1] - a[1]) * t, nx_, ny_
                d -= l
        pts = []
        for k, (x, y) in enumerate(q):
            a, b = q[max(k - 1, 0)], q[min(k + 1, len(q) - 1)]
            l = math.dist(a, b) or 1
            pts.append((x - (b[1] - a[1]) / l * off, y + (b[0] - a[0]) / l * off))
        sc = {"-": "neg", "±": "amb"}.get(s, "pos")
        lx, ly, nx_, ny_ = at(0.80)
        tx, ty = lx + nx_ * off * 2.6, ly + ny_ * off * 2.6
        d = "M" + " L".join(f"{x:.1f},{y:.1f}" for x, y in pts)
        p.append(f'<g class="e {sc}" data-e="{esc(c1)}|{esc(c2)}"><title>{esc(c1)} → {esc(c2)}: '
                 f'{"−" if s == "-" else s}</title>'
                 f'<path d="{d}" marker-end="url(#ah)"/>'
                 f'<text x="{tx:.1f}" y="{ty+5:.1f}" text-anchor="middle">{"−" if s == "-" else s}'
                 f'</text></g>')
    for c in sorted({n for e in edges for n in e}):
        x, y = POS[c]
        kind = CONCEPTS[c][2]
        bx, by = x - NODE_W / 2, y - NODE_H / 2
        cls = "n " + kind + (" fire" if c == "Fire" else "")
        members = ", ".join(CONCEPTS[c][1])
        g = [f'<g class="{cls}" data-n="{esc(c)}"><title>{esc(c)}: {esc(members)}</title>',
             f'<rect class="box" x="{bx}" y="{by}" width="{NODE_W}" height="{NODE_H}" '
             f'rx="{3 if kind == "stock" else 25}"/>']
        if c in rain:
            s = rain[c]
            g.append(f'<text class="nm" x="{x}" y="{y - 2}" text-anchor="middle">{esc(c)}</text>'
                     f'<text class="rain" x="{x}" y="{y + 16}" text-anchor="middle">rain '
                     f'{"−" if s == "-" else s}</text>')
        else:
            g.append(f'<text class="nm" x="{x}" y="{y + 5}" text-anchor="middle">{esc(c)}</text>')
        if c in IN_TABS:
            ty = by - TAB_H
            g.append(f'<rect class="tin" x="{bx + 10}" y="{ty}" width="{NODE_W - 20}" height="{TAB_H}" '
                     f'rx="4"/><text class="tint" x="{x}" y="{ty + 16}" text-anchor="middle">'
                     f'▼ {esc(" · ".join(IN_TABS[c]))}</text>')
        if c in OUT_TABS:
            ty = by + NODE_H
            lab = " · ".join(o.replace(" loss", "") for o, _ in OUT_TABS[c])
            g.append(f'<rect class="tout" x="{bx + 10}" y="{ty}" width="{NODE_W - 20}" height="{TAB_H}" '
                     f'rx="4"/><text class="toutt" x="{x}" y="{ty + 16}" text-anchor="middle">'
                     f'{esc(lab)} loss ▶</text>')
        g.append("</g>")
        p.append("".join(g))
    p.append("</svg>")
    return "".join(p)


def svg_loop(lp):
    chain, signs, n = lp["chain"], lp["signs"], len(lp["chain"])
    w, h = 300, 236
    cx, cy = w / 2, h / 2
    r = 78 if n > 4 else 70
    cls = {"B": "lb", "R": "lr"}.get(lp["kind"], "la")
    p = [f'<svg viewBox="0 0 {w} {h}" class="cyc {cls}" aria-hidden="true">']
    ang = [2 * math.pi * i / n for i in range(n)]
    for i in range(n):
        gap = min(0.42, math.pi / n * 0.55) + 0.12
        a0, a1 = ang[i] + gap, ang[i] + 2 * math.pi / n - gap
        x0, y0 = cx + r * math.sin(a0), cy - r * math.cos(a0)
        x1, y1 = cx + r * math.sin(a1), cy - r * math.cos(a1)
        large = 1 if a1 - a0 > math.pi else 0
        p.append(f'<path d="M{x0:.1f},{y0:.1f} A{r},{r} 0 {large} 1 {x1:.1f},{y1:.1f}" '
                 f'marker-end="url(#ah)"/>')
        am = (a0 + a1) / 2
        s = signs[i]
        p.append(f'<text class="sg" x="{cx + (r - 16) * math.sin(am):.1f}" '
                 f'y="{cy - (r - 16) * math.cos(am) + 5:.1f}" text-anchor="middle">'
                 f'{"−" if s == "-" else s}</text>')
    for a, c in zip(ang, chain):
        x, y = cx + r * math.sin(a), cy - r * math.cos(a)
        p.append(f'<text class="cn" x="{x:.1f}" y="{y + 5:.1f}" text-anchor="middle">{esc(c)}</text>')
    p.append("</svg>")
    return "".join(p)


# --- the page -----------------------------------------------------------------

def loop_key(chain):
    return " > ".join(chain)


def page(map_svg, loops, inner, edges, setting_line, check_line):
    PLAYER_TOOLS = {"Dousing", "Fences"}
    cards = []
    for l in loops:
        name, note = LOOP_NOTES.get(frozenset(l["chain"]) if False else loop_key(l["chain"]),
                                    ("", ""))
        tool = PLAYER_TOOLS & set(l["chain"])
        path = [f'{a}|{b}' for a, b in zip(l["chain"], l["chain"][1:] + l["chain"][:1])]
        kind = {"B": "balancing", "R": "reinforcing"}.get(l["kind"], "sign varies")
        cards.append(
            f'<article class="loop k{l["kind"]}" tabindex="0" data-path="{esc(" ".join(p.replace(" ", "_") for p in path))}">'
            f'<header><span class="id">{esc(l["id"])}</span><h3>{esc(name or " → ".join(l["chain"]))}</h3></header>'
            f'<p class="chain">' + ''.join(f'{esc(c)} <span class="s">{"−" if g == "-" else g}→</span> '
                                         for c, g in zip(l["chain"], l["signs"])) + f'{esc(l["chain"][0])}</p>'
            f'<p>{esc(note)}</p>'
            f'<p class="meta">{kind}{" · runs through the player’s " + esc(" and ".join(sorted(t.lower() for t in tool))) if tool else ""}</p>'
            f'</article>')
    inner_txt = "; ".join(f'{l["id"]} inside {l["chain"][0]}' for l in inner)
    ins = "".join(f'<li><b>{esc(i)}</b> on {esc(INPUT_ON[i])}: {esc(INPUT_NOTES[i])}</li>' for i in INPUT_ON)
    outs = "".join(
        f'<li><b>{esc(o)}</b> from {esc(", ".join(sorted(c for c, v in OUT_TABS.items() if any(x == o for x, _ in v))))}: '
        f'{esc(LOSS_NOTES[o])}</li>' for o in LOSS_NOTES)
    fill = {"map": map_svg, "cards": "".join(cards), "inner": esc(inner_txt), "ins": ins,
            "outs": outs, "setting": esc(setting_line), "check": esc(check_line),
            "nloops": str(len(loops)), "nb": str(sum(l["kind"] == "B" for l in loops)),
            "nr": str(sum(l["kind"] == "R" for l in loops))}
    out = TEMPLATE  # plain replace: the template's CSS is full of braces
    for k, v in fill.items():
        out = out.replace("{" + k + "}", v)
    return out


LOOP_NOTES: dict[str, tuple[str, str]] = {
    "Burn scars > Flora > Fire": (
        "Burnt plants stop slowing fire",
        "Fire kills plants; with fewer plants on the hill, spread runs faster, so more burns."),
    "Dryness > Fire > Grass damage": (
        "Fire dries the hill",
        "Burnt grass leaves ground that dries; dry ground ignites and spreads more."),
    "Burn scars > Grass damage > Dryness > Fire": (
        "Scars keep it dry",
        "Scars keep grass missing for days, which holds dryness up, which feeds the next fire."),
    "Appeal > Visitors > Tokens > Fences > Fuel > Grass damage": (
        "Fences pay for themselves",
        "Visitors' tokens buy fences, fences take fuel off the map, less burns, the hill stays "
        "worth visiting."),
    "Dousing > Fire": (
        "The player answers fire",
        "Fire calls the player; dousing puts it out, spending water."),
    "Fences > Tokens": (
        "Fences cost tokens",
        "Building drains the purse, which caps building."),
    "Fire > Fuel": (
        "Fire eats its fuel",
        "What burns is no longer there to burn."),
    "Fuel > Grass damage": (
        "Damaged grass burns less",
        "More fuel means more burn damage, and damaged grass is not fuel."),
    "Appeal > Visitors > Grass damage": (
        "Crowds trample what they came for",
        "A greener hill draws more visitors, whose feet damage the grass."),
    "Burn scars > Fuel > Fire": (
        "Scars are firebreaks",
        "Fire leaves scars that carry no fire for a while."),
    "Fuel > Grass damage > Trails": (
        "Trails are firebreaks",
        "Worn grass becomes trail, and trail does not burn."),
    "Appeal > Visitors > Tokens > Fences": (
        "Fences put visitors off",
        "Tokens buy fences, and fenced ground lowers appeal, so fewer visitors pay."),
    "Dryness > Fire > Fuel > Grass damage": (
        "A burnt hill has less left to dry",
        "Fire uses up fuel, which cuts burn damage and with it the drying."),
    "Appeal > Visitors > Tokens > Fences > Flora": (
        "Fences clear the plants visitors come for",
        "Fences clear the flora on their tiles, and flora is part of appeal."),
}

TEMPLATE = open(Path(__file__).with_name("review_map_template.html"), encoding="utf-8").read() \
    if Path(__file__).with_name("review_map_template.html").exists() else "{map}"


def main() -> int:
    global POS
    ap = argparse.ArgumentParser()
    ap.add_argument("--set", action="append", default=[], metavar="NAME=VALUE",
                    help="operating point for the link signs (proposals on, a fencing player)")
    ap.add_argument("--print", action="store_true")
    ap.add_argument("--max-len", type=int, default=14)
    ap.add_argument("--search", type=int, default=0, metavar="ITERS")
    ap.add_argument("--seed", type=int, default=0)
    ap.add_argument("--tutte", action="store_true", help="print planar layouts to start from")
    a = ap.parse_args()
    vars_, groups, _ = rx.load_model(rx.MODEL)
    base = {k: float(v) for k, v in (s.split("=", 1) for s in a.set)}
    pts = rx.operating_points(rx.MODEL, list(vars_), base)
    cmap_model = {**rx.chains(vars_), **rx.drawn_as_one(groups)}
    links, kinds = rx.collapse(vars_, rx.derive_links(vars_, pts), cmap_model)
    alloc = {(cmap_model.get(x, x), cmap_model.get(y, y)) for x, y in rx.allocation_links(vars_)}
    loops = rx.drop_detour_duplicates(rx.find_loops(kinds, links, max_len=a.max_len, skip=alloc),
                                      rx.stage_detours(vars_))
    cmap = concept_of()
    drains = {(f, s) for s, v in vars_.items() if v.kind == "stock" for f in v.outflows}
    drains |= {(cmap_model.get(f, f), cmap_model.get(s, s)) for f, s in drains}
    clinks = concept_links(links, cmap, drains)
    edges, rain, ins, outs = drawn(clinks)
    IN_TABS.update(ins)
    OUT_TABS.update(outs)
    import json
    (rx.ROOT / "preview_out").mkdir(exist_ok=True)
    (rx.ROOT / "preview_out" / "paramo_review_edges.json").write_text(json.dumps(
        {"edges": [[a_, b_, s_] for (a_, b_), s_ in edges.items()], "ins": ins,
         "outs": {k: [list(x) for x in v] for k, v in outs.items()}}), encoding="utf-8")
    cl, compound = concept_loops(loops, links, cmap)
    bad = [l for l in cl if not l.get("exact", True)]
    order = {"R": 0, "B": 1, "?": 2}
    cl.sort(key=lambda l: (order[l["kind"]], len(l["chain"]), l["chain"]))
    counts = {"R": 0, "B": 0, "?": 0}
    for l in cl:
        counts[l["kind"]] += 1
        l["id"] = f'{"±" if l["kind"] == "?" else l["kind"]}{counts[l["kind"]]}'
    inner = [l for l in cl if l["inner"]]
    outer = [l for l in cl if not l["inner"]]
    if a.tutte:
        for score, face, pos, c, t, dropped in tutte_layouts(list(edges))[:4]:
            print(f"outer {face}: crossings {len(c)}, through {len(t)} (planar after dropping {dropped})")
            for x in c + t:
                print("    ", x)
            print("    POS = {" + ", ".join(f'"{k}": ({v[0]:.0f}, {v[1]:.0f})' for k, v in sorted(pos.items())) + "}")
        return 0
    if a.search:
        best, pos = search_layout(list(edges), a.search, a.seed)
        POS = pos
        c, t = tangle(edges)
        print(f"cost {best:.1f}: crossings {len(c)}, through boxes {len(t)}")
        print("POS = {" + ", ".join(f'"{k}": {v}' for k, v in sorted(pos.items())) + "}")
        return 0
    POS = {**POS, **LAYOUT}
    cross, thru = tangle(edges)
    if a.print:
        print("drawn edges:")
        for (c1, c2), s in sorted(edges.items()):
            print(f"  {s:>2} {c1} -> {c2}")
        print("rain:", rain, "\ninputs:", ins, "\nlosses:", outs)
        for l in cl:
            print(f"{l['id']:>4} {'inner ' if l['inner'] else ''}" + " -> ".join(
                f"{c} ({s})" for c, s in zip(l["chain"], l["signs"] + [""])))
        print("compound loops (pass a concept twice):", len(compound))
    for b in cross + thru:
        print("  tangle:", b)
    if bad:
        print("loops whose concept signs disagree with the model:", [l["chain"] for l in bad])
    setting = ", ".join(f"{k}={v:g}" for k, v in base.items()) or "defaults (today's code)"
    check = (f"{len(cross)} crossings{' (' + '; '.join(cross) + ')' if cross else ''}, "
             f"{len(thru)} links through a box; "
             f"{len(bad)} loops whose concept signs disagree with the model")
    out = rx.ROOT / "preview_out" / "paramo_review.html"
    out.parent.mkdir(exist_ok=True)
    out.write_text(page(svg_map(edges, rain), outer, inner, edges, setting, check), encoding="utf-8")
    print(f"tangle: {len(cross)} crossings, {len(thru)} through boxes; wrote {out}")
    return 0


LAYOUT: dict[str, tuple[float, float]] = {"Appeal": (1025, 125), "Burn scars": (150, 675), "Dousing": (665, 550), "Dryness": (240, 480), "Fences": (925, 335), "Fire": (450, 555), "Flora": (1030, 705), "Fuel": (475, 375), "Grass damage": (110, 80), "Tokens": (755, 180), "Trails": (505, 260), "Visitors": (505, 60), "Water": (895, 565)}
BEND.update({("Fences", "Flora"): -30, ("Appeal", "Grass damage"): 90, ("Fences", "Grass damage"): 30,
             ("Dryness", "Grass damage"): 30, ("Dryness", "Fire"): 30})

if __name__ == "__main__":
    sys.exit(main())
