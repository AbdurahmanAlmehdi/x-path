import React from 'react';
import {Img, staticFile, useCurrentFrame} from 'remotion';
import {c, ease} from '../theme';
import {progress} from './motion';

// The symbol PNG is 811 × 451; its node (the ring before the arrow) sits at about (564, 253).
const W = 811;
const H = 451;
const NODE = {x: 564, y: 253};

/** The XPath symbol, revealed left to right the way the path runs, with a pulse on its node. */
export const Symbol: React.FC<{width: number; start?: number; duration?: number}> = ({
  width,
  start = 0,
  duration = 26,
}) => {
  const frame = useCurrentFrame();
  const scale = width / W;
  const reveal = progress(frame, start, duration, ease.standard);
  const node = progress(frame, start + duration * 0.6, 14);
  const pulse = (frame - start - duration * 0.6) / 30;
  return (
    <div style={{width, height: H * scale, position: 'relative'}}>
      <Img
        src={staticFile('brand/xpath-symbol-white.png')}
        style={{
          width,
          height: H * scale,
          clipPath: `inset(0 ${(1 - reveal) * 100}% 0 0)`,
          filter: `drop-shadow(0 0 ${18 * node}px ${c.accent}66)`,
        }}
      />
      {pulse > 0 && pulse < 1.4 ? (
        <div
          style={{
            position: 'absolute',
            left: NODE.x * scale,
            top: NODE.y * scale,
            width: 1,
            height: 1,
          }}
        >
          {[0, 0.35].map((offset) => {
            const t = Math.min(1, Math.max(0, pulse - offset));
            const size = 30 * scale * 4 + t * 260 * scale;
            return (
              <div
                key={offset}
                style={{
                  position: 'absolute',
                  left: -size / 2,
                  top: -size / 2,
                  width: size,
                  height: size,
                  borderRadius: '50%',
                  border: `${3 * (1 - t) + 1}px solid ${c.accent}`,
                  opacity: (1 - t) * 0.9 * (t > 0 ? 1 : 0),
                }}
              />
            );
          })}
        </div>
      ) : null}
    </div>
  );
};
