import React from 'react';
import {AbsoluteFill, useCurrentFrame} from 'remotion';
import {c, mono, sans} from '../theme';
import {Backdrop} from '../ui/Backdrop';
import {Symbol} from '../ui/Logo';
import {progress} from '../ui/motion';

const verbs = ['build', 'test', 'sign', 'upload', 'tag', 'track'];

/** XPath, and what it does in one line. */
export const LogoReveal: React.FC = () => {
  const frame = useCurrentFrame();
  const word = progress(frame, 18, 18);
  const tag = progress(frame, 30, 18);
  return (
    <Backdrop>
      <AbsoluteFill style={{alignItems: 'center', justifyContent: 'center'}}>
        <div style={{display: 'flex', alignItems: 'center', gap: 44}}>
          <Symbol width={300} start={2} />
          <div
            style={{
              fontFamily: sans,
              fontSize: 148,
              fontWeight: 600,
              letterSpacing: -5,
              color: c.text,
              opacity: word,
              transform: `translateX(${(1 - word) * -30}px)`,
              clipPath: `inset(0 ${(1 - word) * 100}% 0 0)`,
            }}
          >
            XPath
          </div>
        </div>
        <div
          style={{
            marginTop: 40,
            fontFamily: sans,
            fontSize: 40,
            color: c.text2,
            opacity: tag,
            transform: `translateY(${(1 - tag) * 16}px)`,
          }}
        >
          Self-hosted releases for <span style={{color: c.text}}>Flutter apps.</span>
        </div>
        <div style={{marginTop: 34, display: 'flex', gap: 14}}>
          {verbs.map((verb, i) => {
            const p = progress(frame, 40 + i * 4, 12);
            return (
              <div
                key={verb}
                style={{
                  fontFamily: mono,
                  fontSize: 24,
                  color: c.accentOn,
                  background: c.accentContainer,
                  border: `1px solid ${c.accent}33`,
                  borderRadius: 6,
                  padding: '8px 16px',
                  opacity: p,
                  transform: `translateY(${(1 - p) * 14}px) scale(${0.9 + p * 0.1})`,
                }}
              >
                {verb}
              </div>
            );
          })}
        </div>
      </AbsoluteFill>
    </Backdrop>
  );
};
