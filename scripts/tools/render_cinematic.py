"""Render a CinematicShot to a looping MP4 (and the lossless PNG frames).

    uv run scripts/tools/render_cinematic.py day_frailejon
    uv run scripts/tools/render_cinematic.py night_walk --fps 60 --keep-frames
    uv run scripts/tools/render_cinematic.py res://resources/cinematics/shots/x.tres

Steps:
  1. Godot Movie Maker (--write-movie, --fixed-fps) renders
     scenes/cinematics/cinematic.tscn with --shot=<shot> into
     cinematics_out/<name>/frame########.png + frame.wav. Frame size comes
     from a temporary override.cfg, because project.godot's
     window_width_override beats --resolution and Movie Maker fixes the frame
     size at startup.
  2. The director prints CINEMATIC_MARK start/loop/end frames (written frame
     index == Engine.get_process_frames(), measured). Everything before
     `start` is world generation and is dropped.
  3. ffmpeg builds the loop: frames [loop, end] (the tail rendered past the
     last beat) are blended over the first frames of the shot, so the last
     frame of the file runs straight into the first. Silent unless --audio,
     which crossfades the game audio the same way.

Stdlib only. Godot: $GODOT or the Windows build beside the project. ffmpeg:
$FFMPEG, PATH, or winget's user-scope install.
"""

from __future__ import annotations

import argparse
import glob
import os
import re
import shutil
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
OUT = ROOT / "cinematics_out"
SCENE = "res://scenes/cinematics/cinematic.tscn"
SHOTS = "res://resources/cinematics/shots"
MARK = re.compile(r"^CINEMATIC_MARK (\w+) (\d+)")


def find_godot() -> str:
    env = os.environ.get("GODOT")
    if env:
        return env
    for p in [
        ROOT.parent / "Godot_v4.6.1-stable_win64.exe" / "Godot_v4.6.1-stable_win64_console.exe",
        ROOT.parent / "Godot_v4.6.1-stable_64" / "Godot_v4.6.1-stable_win64_console.exe",
    ]:
        if p.exists():
            return str(p)
    sys.exit("Godot not found: set GODOT to the 4.6.1 executable (_console.exe on Windows).")


def find_ffmpeg() -> str:
    env = os.environ.get("FFMPEG") or shutil.which("ffmpeg")
    if env:
        return env
    # winget installs Gyan.FFmpeg per user; a shell started before the install
    # has no PATH entry for it yet.
    hits = glob.glob(os.path.expandvars(
        r"%LOCALAPPDATA%\Microsoft\WinGet\Packages\Gyan.FFmpeg_*\*\bin\ffmpeg.exe"))
    if hits:
        return sorted(hits)[-1]
    sys.exit("ffmpeg not found: install it (winget install Gyan.FFmpeg) or set FFMPEG.")


def shot_path(arg: str) -> str:
    if arg.startswith("res://"):
        return arg
    return f"{SHOTS}/{arg.removesuffix('.tres')}.tres"


def render(godot: str, shot: str, frames_dir: Path, fps: int, w: int, h: int,
           still: bool = False) -> dict[str, int]:
    if not still:
        if frames_dir.exists():
            shutil.rmtree(frames_dir)
        frames_dir.mkdir(parents=True)
    OUT.mkdir(exist_ok=True)
    # Godot imports anything under res:// it can see; .gdignore hides the
    # thousands of frames from the editor.
    (OUT / ".gdignore").touch()
    override = ROOT / "override.cfg"
    if override.exists():
        sys.exit(f"{override} already exists; refusing to overwrite it.")
    override.write_text(
        "[display]\n"
        f"window/size/window_width_override={w}\n"
        f"window/size/window_height_override={h}\n",
        encoding="utf-8")
    # A still is one pass in a normal window (SNAPSHOT beats save the frames);
    # --fixed-fps keeps its timing identical to a render's.
    movie = [] if still else ["--write-movie", str(frames_dir / "frame.png")]
    cmd = [godot, "--path", str(ROOT), "--fixed-fps", str(fps), *movie,
           "--scene", SCENE, "--", f"--shot={shot}", *(["--once"] if still else [])]
    marks: dict[str, int] = {}
    try:
        proc = subprocess.Popen(cmd, stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
                                text=True, encoding="utf-8", errors="replace")
        assert proc.stdout is not None
        for line in proc.stdout:
            m = MARK.match(line)
            if m:
                marks[m.group(1)] = int(m.group(2))
            if m or "ERROR" in line or "WARNING: Cinematic" in line or "recording movie" in line \
                    or "CinematicDirector: route" in line or "CinematicDirector: edge" in line \
                    or "CinematicDirector: snapshot" in line:
                print("  godot:", line.rstrip())
        proc.wait()
    finally:
        override.unlink(missing_ok=True)
    if proc.returncode != 0:
        sys.exit(f"Godot exited with {proc.returncode}.")
    if still:
        return marks
    if not {"start", "loop", "end"} <= marks.keys():
        sys.exit(f"Missing CINEMATIC_MARK lines (got {marks}); see the Godot output above.")
    return marks


def encode(ffmpeg: str, frames_dir: Path, marks: dict[str, int], fps: int, out: Path,
           crf: int, audio: bool) -> None:
    s, l, e = marks["start"], marks["loop"], marks["end"]
    body = l - s                 # frames in one loop
    x = min(e - l + 1, body)     # crossfade frames rendered past the loop point
    wav = frames_dir / "frame.wav"
    cmd = [ffmpeg, "-loglevel", "error", "-y",
           "-framerate", str(fps), "-start_number", str(s),
           "-i", str(frames_dir / "frame%08d.png")]
    has_audio = audio and wav.exists()
    if has_audio:
        cmd += ["-ss", f"{s / fps:.6f}", "-i", str(wav)]
    if x > 0:
        xs = x / fps
        v = (f"[0:v]split=3[va][vb][vc];"
             f"[va]trim=start_frame=0:end_frame={x},setpts=PTS-STARTPTS[head];"
             f"[vb]trim=start_frame={x}:end_frame={body},setpts=PTS-STARTPTS[mid];"
             f"[vc]trim=start_frame={body}:end_frame={body + x},setpts=PTS-STARTPTS[tail];"
             f"[tail][head]blend=all_expr='A*(1-N/{x})+B*(N/{x})'[xf];"
             f"[xf][mid]concat=n=2:v=1:a=0[v]")
        a = ""
        if has_audio:
            a = (f";[1:a]asplit=3[aa][ab][ac];"
                 f"[aa]atrim=0:{xs:.6f},asetpts=PTS-STARTPTS,afade=t=in:d={xs:.6f}[ahead];"
                 f"[ab]atrim={xs:.6f}:{body / fps:.6f},asetpts=PTS-STARTPTS[amid];"
                 f"[ac]atrim={body / fps:.6f}:{(body + x) / fps:.6f},asetpts=PTS-STARTPTS,"
                 f"afade=t=out:d={xs:.6f}[atail];"
                 f"[atail][ahead]amix=inputs=2:normalize=0[axf];"
                 f"[axf][amid]concat=n=2:v=0:a=1[a]")
        cmd += ["-filter_complex", v + a, "-map", "[v]"]
        if has_audio:
            cmd += ["-map", "[a]"]
    else:
        cmd += ["-frames:v", str(body)]
        if has_audio:
            cmd += ["-t", f"{body / fps:.6f}"]
    # yuv420p for players and socials; at 4x the 2x2 chroma blocks sit inside
    # one texel, so pixel edges keep their colour.
    cmd += ["-c:v", "libx264", "-preset", "slow", "-crf", str(crf), "-pix_fmt", "yuv420p",
            "-movflags", "+faststart"]
    if has_audio:
        cmd += ["-c:a", "aac", "-b:a", "192k"]
    cmd += [str(out)]
    subprocess.run(cmd, check=True)
    print(f"  loop {body} frames ({body / fps:.2f} s) + {x}-frame crossfade -> {out}")


def main() -> None:
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("shot", help="shot name under resources/cinematics/shots, or a res:// path")
    ap.add_argument("--fps", type=int, default=30)
    ap.add_argument("--resolution", default="1920x1080", help="WxH; keep it a multiple of the shot's pixel_scale")
    ap.add_argument("--crf", type=int, default=14, help="x264 quality, lower is better")
    ap.add_argument("--still", action="store_true",
                    help="one pass without Movie Maker; the shot's SNAPSHOT beats write the PNGs")
    ap.add_argument("--audio", action="store_true",
                    help="mux the game audio (footsteps, voice); silent by default")
    ap.add_argument("--keep-frames", action="store_true", help="keep the PNG frames and WAV")
    ap.add_argument("--encode-only", action="store_true", help="re-encode kept frames (needs a marks file)")
    args = ap.parse_args()

    shot = shot_path(args.shot)
    name = Path(shot).stem
    frames_dir = OUT / name
    marks_file = frames_dir / "marks.txt"
    w, h = (int(v) for v in args.resolution.lower().split("x"))
    if args.still:
        print(f"Still pass of {shot} at {w}x{h}")
        render(find_godot(), shot, frames_dir, args.fps, w, h, still=True)
        return
    ffmpeg = find_ffmpeg()

    if args.encode_only:
        marks = dict((k, int(v)) for k, v in (ln.split() for ln in marks_file.read_text().splitlines()))
    else:
        print(f"Rendering {shot} at {w}x{h} @ {args.fps} fps")
        marks = render(find_godot(), shot, frames_dir, args.fps, w, h)
        marks_file.write_text("".join(f"{k} {v}\n" for k, v in marks.items()))
    encode(ffmpeg, frames_dir, marks, args.fps, OUT / f"{name}.mp4", args.crf, args.audio)
    if not args.keep_frames and not args.encode_only:
        shutil.rmtree(frames_dir)


if __name__ == "__main__":
    main()
