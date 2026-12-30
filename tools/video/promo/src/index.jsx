import React from "react";
import { AbsoluteFill, Audio, Composition, Sequence, registerRoot, staticFile, useCurrentFrame } from "remotion";
import { Backdrop } from "./parts.jsx";
import { Best } from "./Best.jsx";
import { Board } from "./Board.jsx";
import { Decide } from "./Decide.jsx";
import { Figures } from "./Figures.jsx";
import { Finale } from "./Finale.jsx";
import { Junk } from "./Junk.jsx";
import { Logo } from "./Logo.jsx";
import { Pile } from "./Pile.jsx";
import { Private } from "./Private.jsx";
import { FPS, FRAMES, frameOf, scenes, shakeAt } from "./time.js";

const PARTS = { pile: Pile, logo: Logo, junk: Junk, best: Best, decide: Decide, private: Private, figures: Figures, board: Board, finale: Finale };

function Promo() {
  const frame = useCurrentFrame();
  const names = Object.keys(PARTS);
  return (
    <AbsoluteFill style={{ background: "#08080d", overflow: "hidden" }}>
      <Audio src={staticFile("promo.wav")} />
      <Backdrop />
      <AbsoluteFill style={{ transform: shakeAt(frame) }}>
        {names.map((name, index) => {
          const from = frameOf(scenes[name]);
          const until = index + 1 < names.length ? frameOf(scenes[names[index + 1]]) : FRAMES;
          const Part = PARTS[name];
          return <Sequence key={name} name={name} from={from} durationInFrames={until - from}><Part /></Sequence>;
        })}
      </AbsoluteFill>
    </AbsoluteFill>
  );
}

registerRoot(() => <Composition id="promo" component={Promo} width={1920} height={1080} fps={FPS} durationInFrames={FRAMES} />);
