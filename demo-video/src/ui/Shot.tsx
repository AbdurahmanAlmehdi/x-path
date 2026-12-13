import React from 'react';
import {Img, interpolate, staticFile, useCurrentFrame} from 'remotion';
import {c, ease, mono} from '../theme';
import {Cursor, CursorKey} from './Cursor';
import {progress} from './motion';
import {Window} from './Window';

// The captures are 3024 × 1898 retina PNGs of a window that is 1383 × 868 points.
// Every coordinate below is in those points.
export const SHOT_W = 1383;
export const SHOT_H = 868;

export type CameraKey = {frame: number; scale: number; x: number; y: number};
export type Highlight = {from: number; rect: [number, number, number, number]; label?: string};
export type Layer = {src: string; from: number};

/** A real capture of the XPath app in a window, with a camera, highlights and a pointer. */
export const Shot: React.FC<{
  layers: Layer[];
  width: number;
  camera: CameraKey[];
  highlights?: Highlight[];
  cursor?: CursorKey[];
  clicks?: number[];
  title?: string;
}> = ({layers, width, camera, highlights = [], cursor, clicks, title = 'XPath'}) => {
  const frame = useCurrentFrame();
  const k = width / SHOT_W;
  const height = SHOT_H * k;
  const frames = camera.map((key) => key.frame);
  const at = (values: number[]) =>
    camera.length === 1
      ? values[0]
      : interpolate(frame, frames, values, {
          extrapolateLeft: 'clamp',
          extrapolateRight: 'clamp',
          easing: ease.standard,
        });
  const s = at(camera.map((key) => key.scale));
  const fx = at(camera.map((key) => key.x)) * k;
  const fy = at(camera.map((key) => key.y)) * k;
  const tx = Math.min(0, Math.max(width - width * s, width / 2 - fx * s));
  const ty = Math.min(0, Math.max(height - height * s, height / 2 - fy * s));
  const visible = [...layers].reverse().find((layer) => frame >= layer.from) ?? layers[0];
  return (
    <Window width={width} height={height + 40} title={title} background={c.window}>
      <div
        style={{
          position: 'absolute',
          width,
          height,
          transformOrigin: '0 0',
          transform: `translate(${tx}px, ${ty}px) scale(${s})`,
        }}
      >
        {layers.map((layer) => (
          <Img
            key={layer.src}
            src={staticFile(layer.src)}
            style={{
              position: 'absolute',
              inset: 0,
              width,
              height,
              opacity: layer === visible ? 1 : 0,
            }}
          />
        ))}
        {highlights.map(({from, rect: [x0, y0, x1, y1], label}) => {
          const p = progress(frame, from, 16);
          if (p === 0) return null;
          return (
            <div
              key={`${from}-${x0}`}
              style={{
                position: 'absolute',
                left: x0 * k - 6,
                top: y0 * k - 6,
                width: (x1 - x0) * k + 12,
                height: (y1 - y0) * k + 12,
                borderRadius: 10,
                border: `2.5px solid ${c.accent}`,
                boxShadow: `0 0 0 ${9999}px rgba(10,10,9,${0.5 * p}), 0 0 30px ${c.accent}66`,
                opacity: p,
                transform: `scale(${1.04 - p * 0.04})`,
              }}
            >
              {label ? (
                <div
                  style={{
                    position: 'absolute',
                    left: -2,
                    top: -40,
                    fontFamily: mono,
                    fontSize: 15,
                    fontWeight: 500,
                    color: c.onAccent,
                    background: c.accent,
                    padding: '5px 10px',
                    borderRadius: 6,
                    whiteSpace: 'nowrap',
                  }}
                >
                  {label}
                </div>
              ) : null}
            </div>
          );
        })}
        {cursor ? (
          <div style={{position: 'absolute', inset: 0, transform: `scale(${k})`, transformOrigin: '0 0'}}>
            <Cursor path={cursor} clicks={clicks} />
          </div>
        ) : null}
      </div>
    </Window>
  );
};
