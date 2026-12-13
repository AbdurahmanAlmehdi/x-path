import React from 'react';
import {useCurrentFrame} from 'remotion';
import {c, mono} from '../theme';
import {caretOn, typed} from './motion';
import {Window} from './Window';

/** A prompt that is typed, a line of output, or any node of its own [height]. */
export type TermLine = {
  at: number;
  prompt?: string;
  cps?: number;
  promptGlyph?: string;
  text?: string;
  color?: string;
  bold?: boolean;
  node?: React.ReactNode;
  height?: number;
};

const LINE_H = 28;

/** A terminal that types its prompts and prints its output, pinned to the bottom like a real one. */
export const Terminal: React.FC<{
  width: number;
  height: number;
  title: string;
  lines: TermLine[];
  fontSize?: number;
}> = ({width, height, title, lines, fontSize = 17}) => {
  const frame = useCurrentFrame();
  const visible = lines.filter((line) => frame >= line.at);
  const bodyH = height - 40 - 36;
  const contentH = visible.reduce((sum, line) => sum + (line.node ? line.height ?? LINE_H : LINE_H), 0);
  const offset = Math.max(0, contentH - bodyH);
  const last = visible[visible.length - 1];
  return (
    <Window width={width} height={height} title={title} titleFont="mono" background="#0E0E0D">
      <div style={{position: 'absolute', left: 26, right: 26, top: 18, transform: `translateY(${-offset}px)`}}>
        {visible.map((line, i) => {
          if (line.prompt !== undefined) {
            const text = typed(line.prompt, frame, line.at, line.cps ?? 60);
            const typing = text.length < line.prompt.length || line === last;
            return (
              <div key={i} style={{height: LINE_H, fontFamily: mono, fontSize, color: c.text, whiteSpace: 'pre', display: 'flex', alignItems: 'center'}}>
                <span style={{color: c.positive}}>{line.promptGlyph ?? '~/brew_app'}</span>
                <span style={{color: c.accent}}>{' ❯ '}</span>
                <span>{text}</span>
                {typing && caretOn(frame) ? (
                  <span style={{display: 'inline-block', width: fontSize * 0.6, height: fontSize * 1.2, background: c.text, marginLeft: 1}} />
                ) : null}
              </div>
            );
          }
          if (line.node) {
            return (
              <div key={i} style={{height: line.height}}>
                {line.node}
              </div>
            );
          }
          return (
            <div
              key={i}
              style={{
                height: LINE_H,
                fontFamily: mono,
                fontSize,
                lineHeight: `${LINE_H}px`,
                color: line.color ?? c.logText,
                fontWeight: line.bold ? 600 : 400,
                whiteSpace: 'pre',
              }}
            >
              {line.text}
            </div>
          );
        })}
      </div>
    </Window>
  );
};
