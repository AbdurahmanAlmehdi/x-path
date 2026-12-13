import React from 'react';
import {useCurrentFrame} from 'remotion';
import {c, mono, sans} from '../theme';
import {progress} from './motion';

/**
 * A scene's caption: a mono eyebrow, then a headline whose words rise in one after another.
 * `accent` words (wrapped in *asterisks*) are drawn in the accent colour.
 */
export const Headline: React.FC<{
  eyebrow?: string;
  text: string;
  sub?: string;
  start?: number;
  size?: number;
  align?: 'left' | 'center';
  width?: number;
  accent?: string;
  style?: React.CSSProperties;
}> = ({eyebrow, text, sub, start = 0, size = 64, align = 'left', width = 760, accent = c.accent, style}) => {
  const frame = useCurrentFrame();
  const words = text.split(' ');
  const eyebrowIn = progress(frame, start, 14);
  return (
    <div style={{width, textAlign: align, ...style}}>
      {eyebrow ? (
        <div
          style={{
            fontFamily: mono,
            fontSize: 20,
            fontWeight: 500,
            letterSpacing: 2.4,
            textTransform: 'uppercase',
            color: accent,
            marginBottom: 18,
            opacity: eyebrowIn,
            transform: `translateX(${(1 - eyebrowIn) * (align === 'left' ? -16 : 0)}px)`,
          }}
        >
          {eyebrow}
        </div>
      ) : null}
      <div
        style={{
          fontFamily: sans,
          fontSize: size,
          fontWeight: 600,
          lineHeight: 1.08,
          letterSpacing: -size * 0.025,
          color: c.text,
        }}
      >
        {words.map((word, i) => {
          const p = progress(frame, start + 4 + i * 3, 16);
          const highlighted = word.startsWith('*');
          const clean = word.replaceAll('*', '');
          return (
            <span
              key={i}
              style={{
                display: 'inline-block',
                marginRight: size * 0.24,
                opacity: p,
                transform: `translateY(${(1 - p) * size * 0.45}px)`,
                filter: `blur(${(1 - p) * 6}px)`,
                color: highlighted ? accent : undefined,
              }}
            >
              {clean}
            </span>
          );
        })}
      </div>
      {sub ? (
        <div
          style={{
            fontFamily: sans,
            fontSize: size * 0.4,
            lineHeight: 1.4,
            color: c.text2,
            marginTop: 22,
            opacity: progress(frame, start + 10 + words.length * 3, 18),
          }}
        >
          {sub}
        </div>
      ) : null}
    </div>
  );
};
