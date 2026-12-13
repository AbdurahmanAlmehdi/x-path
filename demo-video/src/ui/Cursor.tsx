import React from 'react';
import {interpolate, useCurrentFrame} from 'remotion';
import {ease} from '../theme';

export type CursorKey = {frame: number; x: number; y: number};

/**
 * A macOS pointer that glides between keyframes and shows a ripple on each frame in [clicks].
 * Coordinates are in the parent's space.
 */
export const Cursor: React.FC<{path: CursorKey[]; clicks?: number[]; appear?: number}> = ({
  path,
  clicks = [],
  appear = path[0]?.frame ?? 0,
}) => {
  const frame = useCurrentFrame();
  const frames = path.map((k) => k.frame);
  const opts = {extrapolateLeft: 'clamp', extrapolateRight: 'clamp', easing: ease.standard} as const;
  // Piecewise so each leg gets its own easing.
  let x = path[0].x;
  let y = path[0].y;
  for (let i = 0; i < path.length - 1; i++) {
    if (frame >= frames[i]) {
      x = interpolate(frame, [frames[i], frames[i + 1]], [path[i].x, path[i + 1].x], opts);
      y = interpolate(frame, [frames[i], frames[i + 1]], [path[i].y, path[i + 1].y], opts);
    }
  }
  const opacity = interpolate(frame, [appear, appear + 6], [0, 1], {
    extrapolateLeft: 'clamp',
    extrapolateRight: 'clamp',
  });
  const pressed = clicks.some((f) => frame >= f && frame < f + 5);
  return (
    <>
      {clicks.map((f) => {
        const t = frame - f;
        if (t < 0 || t > 18) return null;
        const p = t / 18;
        return (
          <div
            key={f}
            style={{
              position: 'absolute',
              left: x - 28 * (0.4 + p),
              top: y - 28 * (0.4 + p),
              width: 56 * (0.4 + p),
              height: 56 * (0.4 + p),
              borderRadius: '50%',
              border: '2px solid rgba(255,255,255,0.8)',
              opacity: 1 - p,
              pointerEvents: 'none',
            }}
          />
        );
      })}
      <svg
        width={30}
        height={30}
        viewBox="0 0 24 24"
        style={{
          position: 'absolute',
          left: x - 5,
          top: y - 3,
          opacity,
          transform: `scale(${pressed ? 0.86 : 1})`,
          transformOrigin: '5px 3px',
          filter: 'drop-shadow(0 2px 3px rgba(0,0,0,0.5))',
        }}
      >
        <path
          d="M5 3v16l4.4-4.1 3 6.6 2.7-1.2-3-6.5 6.1-.2z"
          fill="#000"
          stroke="#fff"
          strokeWidth="1.4"
          strokeLinejoin="round"
        />
      </svg>
    </>
  );
};
