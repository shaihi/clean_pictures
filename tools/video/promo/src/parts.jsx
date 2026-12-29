import React from "react";
import { AbsoluteFill, Easing, Img, interpolate, random, staticFile, useCurrentFrame } from "remotion";
import { beat, decay } from "./time.js";

export const COLOR = { red: "#ff3b30", pink: "#ff2d6f", orange: "#ff8a3d", yellow: "#ffd60a", green: "#30d158", blue: "#0a84ff" };
export const FONT = "'Avenir Next Condensed', 'Helvetica Neue', sans-serif";
export const photo = (name) => staticFile(`photos/${name}.jpg`);
export const clamp = { extrapolateLeft: "clamp", extrapolateRight: "clamp" };

/** 0 to 1 with a small overshoot. */
export const pop = (since, length = 9) => interpolate(since, [0, length], [0, 1], { ...clamp, easing: Easing.out(Easing.back(1.7)) });
export const ease = (since, length = 12) => interpolate(since, [0, length], [0, 1], { ...clamp, easing: Easing.out(Easing.cubic) });

/** Dark stage with coloured light that breathes with the beat. */
export function Backdrop() {
  const frame = useCurrentFrame();
  const glow = 0.42 + 0.3 * beat(frame);
  const drift = Math.sin(frame / 60) * 12;
  return (
    <AbsoluteFill>
      <AbsoluteFill style={{ opacity: glow, background: `radial-gradient(60% 70% at ${22 + drift}% 105%, ${COLOR.pink}, transparent 70%), radial-gradient(55% 60% at ${80 - drift}% -5%, ${COLOR.orange}, transparent 70%)` }} />
      <AbsoluteFill style={{ opacity: 0.09, backgroundImage: "linear-gradient(#fff 1px, transparent 1px), linear-gradient(90deg, #fff 1px, transparent 1px)", backgroundSize: "96px 96px", backgroundPosition: `0 ${(frame * 3) % 96}px` }} />
      <AbsoluteFill style={{ background: "radial-gradient(75% 75% at 50% 50%, transparent 55%, #000c)" }} />
    </AbsoluteFill>
  );
}

/** Huge words that slam into place at a frame of the scene. */
export function Slam({ at = 0, until = Infinity, size = 200, y = 0, color = "#fff", tilt = -3, children, style }) {
  const frame = useCurrentFrame();
  if (frame < at || frame >= until) return null;
  const since = frame - at;
  const scale = 1 + 1.6 * decay(since, 5) + since * 0.0009;
  return (
    <AbsoluteFill style={{ alignItems: "center", justifyContent: "center" }}>
      <div style={{
        transform: `translateY(${y}px) rotate(${tilt}deg) scale(${scale})`, opacity: Math.min(1, 0.35 + since / 3), color, fontFamily: FONT, fontWeight: 900,
        fontSize: size, lineHeight: 0.95, letterSpacing: -size * 0.015, textAlign: "center", textTransform: "uppercase", whiteSpace: "nowrap",
        textShadow: `0 ${size * 0.04}px 0 #0009, 0 0 ${size * 0.35}px #000b`, filter: since < 3 ? `blur(${(3 - since) * 5}px)` : "none", ...style,
      }}>{children}</div>
    </AbsoluteFill>
  );
}

/** A printed photo with a white border. */
export function Print({ name, width, height, x = 0, y = 0, turn = 0, scale = 1, style, children, frameColor = "#fdfdfb" }) {
  return (
    <div style={{
      position: "absolute", left: "50%", top: "50%", width, height, marginLeft: -width / 2, marginTop: -height / 2, transform: `translate(${x}px, ${y}px) rotate(${turn}deg) scale(${scale})`,
      background: frameColor, padding: 14, boxSizing: "border-box", borderRadius: 6, boxShadow: "0 24px 60px #000a", ...style,
    }}>
      <Img src={photo(name)} style={{ width: "100%", height: "100%", objectFit: "cover", display: "block" }} />
      {children}
    </div>
  );
}

/** A rubber stamp that hits at a frame. */
export function Stamp({ at, color, size = 150, x = 0, y = 0, tilt = -9, children }) {
  const since = useCurrentFrame() - at;
  if (since < -3) return null;
  const scale = since < 0 ? interpolate(since, [-3, 0], [3.4, 1], clamp) : 1 + 0.12 * decay(since, 8);
  return (
    <AbsoluteFill style={{ alignItems: "center", justifyContent: "center" }}>
      <div style={{
        transform: `translate(${x}px, ${y}px) rotate(${tilt}deg) scale(${scale})`, opacity: since < 0 ? 0.6 : 1, color: "#fff", background: color, border: "10px solid #fff", borderRadius: 26,
        padding: `${size * 0.04}px ${size * 0.28}px`, fontFamily: FONT, fontWeight: 900, fontSize: size, lineHeight: 1.12, letterSpacing: 2, boxShadow: `0 0 90px ${color}, 0 20px 50px #000a`,
      }}>{children}</div>
    </AbsoluteFill>
  );
}

/** Splits a box into triangles, with uneven edges, once per seed. */
function triangles(seed, columns, rows) {
  const corner = (c, r) => {
    const loose = (edge, name) => (edge ? 0 : (random(`${seed}${name}${c}-${r}`) - 0.5) * 0.75);
    return [((c + loose(c === 0 || c === columns, "x")) / columns) * 100, ((r + loose(r === 0 || r === rows, "y")) / rows) * 100];
  };
  const out = [];
  for (let c = 0; c < columns; c++) for (let r = 0; r < rows; r++) {
    const [a, b, d, e] = [corner(c, r), corner(c + 1, r), corner(c + 1, r + 1), corner(c, r + 1)];
    out.push([a, b, d], [a, d, e]);
  }
  return out;
}

/** Shows its children whole until `at`, then breaks them like glass. */
export function Shatter({ at, seed, width, height, columns = 5, rows = 4, x = 0, y = 0, turn = 0, force = 1, children }) {
  const since = useCurrentFrame() - at;
  const box = { position: "absolute", left: "50%", top: "50%", width, height, marginLeft: -width / 2, marginTop: -height / 2 };
  const place = `translate(${x}px, ${y}px) rotate(${turn}deg)`;
  if (since < 0) return <div style={{ ...box, transform: place }}>{children}</div>;
  if (since > 26) return null;
  return (
    <div style={{ ...box, transform: place }}>
      {triangles(seed, columns, rows).map((points, index) => {
        const [cx, cy] = [0, 1].map((axis) => (points[0][axis] + points[1][axis] + points[2][axis]) / 3);
        const wild = (name) => random(`${seed}${name}${index}`) - 0.5;
        const travel = since * force * (1 + wild("v"));
        const dx = ((cx - 50) * 0.75 + wild("a") * 22) * travel;
        const dy = ((cy - 50) * 0.55 + wild("b") * 18) * travel + since * since * 1.5;
        return (
          <div key={index} style={{
            position: "absolute", inset: 0, clipPath: `polygon(${points.map((p) => `${p[0]}% ${p[1]}%`).join(",")})`, transformOrigin: `${cx}% ${cy}%`,
            transform: `translate(${dx}px, ${dy}px) rotate(${wild("r") * since * 34}deg) scale(${1 - since * 0.012})`, opacity: interpolate(since, [12, 26], [1, 0], clamp),
          }}>{children}</div>
        );
      })}
    </div>
  );
}

/** Short bright ring and sparks on a hit. */
export function Burst({ at, color = COLOR.yellow, count = 26, seed = "burst", reach = 900 }) {
  const since = useCurrentFrame() - at;
  if (since < 0 || since > 20) return null;
  const far = ease(since, 20);
  return (
    <AbsoluteFill style={{ alignItems: "center", justifyContent: "center" }}>
      <div style={{ position: "absolute", width: far * reach * 2, height: far * reach * 2, borderRadius: "50%", border: `${24 * (1 - far)}px solid ${color}`, opacity: 1 - far }} />
      {Array.from({ length: count }, (_, i) => {
        const angle = (i / count) * 360 + random(`${seed}${i}`) * 14;
        const distance = far * reach * (0.5 + random(`${seed}d${i}`) * 0.7);
        return <div key={i} style={{ position: "absolute", width: 90 * (1 - far) + 6, height: 7, borderRadius: 4, background: i % 3 ? color : "#fff", transform: `rotate(${angle}deg) translateX(${distance}px)`, opacity: 1 - far }} />;
      })}
    </AbsoluteFill>
  );
}
