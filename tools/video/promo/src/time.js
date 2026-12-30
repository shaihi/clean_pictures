import { random } from "remotion";
import timeline from "../timeline.json";

export const { scenes } = timeline;
export const FPS = timeline.fps;
export const STEP = (60 / timeline.bpm / 4) * FPS;
export const FRAMES = timeline.bars * 16 * STEP;
export const frameOf = (step) => step * STEP;

/** The frames of these steps, counted from the start of a scene. */
export const within = (scene, steps) => [].concat(steps).map((step) => frameOf(step - scenes[scene]));

/** 1 on the hit, fading to 0 over about `length` frames. */
export const decay = (since, length) => (since < 0 ? 0 : Math.exp((-3 * since) / length));

/** 1 on every beat, while the band plays. */
export function beat(frame) {
  const step = frame / STEP;
  const playing = (step >= scenes.logo && step < scenes.private) || step >= scenes.board;
  return playing && step < timeline.lastChord ? decay(frame % (STEP * 4), 9) : 0;
}

const HITS = [
  [timeline.enough, 14], [scenes.logo, 34], [scenes.best, 8], [timeline.keep, 16], [scenes.decide, 10],
  [timeline.lock, 7], [timeline.total, 22], [scenes.board, 18], [scenes.finale, 26], [timeline.lastChord, 22],
  ...timeline.stamps.map((step) => [step, 22]), ...timeline.shatters.map((step) => [step, 12]),
];

/** The whole picture jolts on every hit in the music. */
export function shakeAt(frame) {
  const force = HITS.reduce((sum, [step, size]) => sum + size * decay(frame - frameOf(step), 12), 0);
  const swing = (name) => (random(`${name}${frame}`) - 0.5) * 2 * force;
  return `translate(${swing("x")}px, ${swing("y")}px) rotate(${swing("r") * 0.03}deg) scale(${1 + force * 0.0012})`;
}
export { timeline };
