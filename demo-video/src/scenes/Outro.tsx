import React from 'react';
import {AbsoluteFill, useCurrentFrame} from 'remotion';
import {c, mono, sans} from '../theme';
import {Backdrop} from '../ui/Backdrop';
import {Symbol} from '../ui/Logo';
import {progress} from '../ui/motion';

const surfaces = ['macOS app', 'web dashboard', 'xp CLI', 'xp mcp', 'Linux & Mac runners'];

/** XPath 1.0: what it is and where to get it. */
export const Outro: React.FC = () => {
  const frame = useCurrentFrame();
  const word = progress(frame, 14, 18);
  const line = progress(frame, 26, 16);
  const url = progress(frame, 44, 16);
  return (
    <Backdrop>
      <AbsoluteFill style={{alignItems: 'center', justifyContent: 'center'}}>
        <div style={{display: 'flex', alignItems: 'center', gap: 36}}>
          <Symbol width={230} start={0} duration={22} />
          <div
            style={{
              fontFamily: sans,
              fontSize: 124,
              fontWeight: 600,
              letterSpacing: -4,
              color: c.text,
              opacity: word,
              clipPath: `inset(0 ${(1 - word) * 100}% 0 0)`,
            }}
          >
            XPath <span style={{fontFamily: mono, fontWeight: 500, fontSize: 64, color: c.accent, letterSpacing: 0}}>1.0</span>
          </div>
        </div>
        <div
          style={{
            fontFamily: sans,
            fontSize: 38,
            color: c.text,
            marginTop: 34,
            opacity: line,
            transform: `translateY(${(1 - line) * 14}px)`,
          }}
        >
          Open source · Apache-2.0 · Self-hosted
        </div>
        <div style={{display: 'flex', gap: 12, marginTop: 24}}>
          {surfaces.map((surface, i) => {
            const p = progress(frame, 32 + i * 3, 12);
            return (
              <div key={surface} style={{fontFamily: mono, fontSize: 21, color: c.text2, opacity: p}}>
                {surface}
                {i < surfaces.length - 1 ? <span style={{color: c.disabled}}>{'  ·'}</span> : null}
              </div>
            );
          })}
        </div>
        <div
          style={{
            marginTop: 48,
            display: 'flex',
            alignItems: 'center',
            gap: 14,
            fontFamily: mono,
            fontSize: 30,
            color: c.onAccent,
            background: c.accent,
            borderRadius: 12,
            padding: '16px 28px',
            opacity: url,
            transform: `scale(${0.94 + url * 0.06})`,
            boxShadow: `0 0 ${40 * url}px ${c.accent}55`,
          }}
        >
          github.com/AbdurahmanAlmehdi/x-path
        </div>
        <div style={{fontFamily: sans, fontSize: 22, color: c.text2, marginTop: 20, opacity: progress(frame, 54, 14)}}>
          Notarized DMG, Linux bundles and a Docker image on the Releases page
        </div>
      </AbsoluteFill>
    </Backdrop>
  );
};
