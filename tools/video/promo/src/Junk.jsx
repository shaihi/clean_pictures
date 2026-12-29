import React from "react";
import { AbsoluteFill, Sequence, useCurrentFrame } from "remotion";
import { Burst, COLOR, Print, Shatter, Slam, Stamp, pop } from "./parts.jsx";
import { within, timeline } from "./time.js";

const KINDS = [
  { word: "Duplicates", photos: ["sunset-2", "sunset-3", "sunset-1"], size: [600, 440] },
  { word: "Blurry shots", photos: ["blurry-3", "blurry-2", "blurry-1"], size: [560, 500] },
  { word: "Screenshots", photos: ["screenshot"], size: [360, 620] },
  { word: "Old receipts", photos: ["receipt"], size: [600, 600] },
  { word: "Pocket shots", photos: ["floor", "pocket"], size: [660, 480] },
];
const BAR = 48;

/** One kind of clutter per bar: it lands, gets the stamp, and breaks. */
export function Junk() {
  const stamps = within("junk", timeline.stamps);
  const cracks = within("junk", timeline.shatters);
  return (
    <AbsoluteFill>
      {KINDS.map((kind, index) => (
        <Sequence key={kind.word} from={index * BAR} durationInFrames={BAR}>
          <Kind {...kind} stampAt={stamps[index] - index * BAR} crackAt={cracks[index] - index * BAR} />
        </Sequence>
      ))}
    </AbsoluteFill>
  );
}

function Kind({ word, photos, size: [width, height], stampAt, crackAt }) {
  const frame = useCurrentFrame();
  const middle = (photos.length - 1) / 2;
  return (
    <AbsoluteFill>
      {photos.map((name, index) => {
        const arrive = pop(frame - index * 3, 10);
        const x = (index - middle) * (width * 0.92);
        const turn = (index - middle) * 5 + (photos.length === 1 ? -4 : 0);
        return (
          <Shatter key={name} at={crackAt} seed={word + index} width={width} height={height} x={x} y={-90 + (1 - arrive) * 900} turn={turn} rows={photos.length === 1 ? 6 : 4}>
            <Print name={name} width={width} height={height} />
          </Shatter>
        );
      })}
      <Burst at={stampAt} color={COLOR.red} seed={word} reach={760} />
      {frame < crackAt + 2 && <Stamp at={stampAt} color={COLOR.red} size={190} y={-90}>DELETE</Stamp>}
      <Slam at={0} size={230} y={385} tilt={-2}>{word}</Slam>
    </AbsoluteFill>
  );
}
