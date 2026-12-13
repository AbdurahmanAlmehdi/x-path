import React from 'react';
import {AbsoluteFill, useCurrentFrame} from 'remotion';
import {c} from '../theme';

/** The stage every scene sits on: window black, a drifting accent glow and a faint dot grid. */
export const Backdrop: React.FC<{glow?: string; children?: React.ReactNode}> = ({
  glow = c.accent,
  children,
}) => {
  const frame = useCurrentFrame();
  const x = 50 + Math.sin(frame / 90) * 8;
  const y = 40 + Math.cos(frame / 110) * 6;
  return (
    <AbsoluteFill style={{backgroundColor: c.window, overflow: 'hidden'}}>
      <AbsoluteFill
        style={{
          background: `radial-gradient(60% 55% at ${x}% ${y}%, ${glow}22 0%, transparent 70%)`,
        }}
      />
      <AbsoluteFill
        style={{
          backgroundImage: `radial-gradient(${c.border} 1.2px, transparent 1.2px)`,
          backgroundSize: '32px 32px',
          backgroundPosition: `${(frame * 0.15) % 32}px 0px`,
          opacity: 0.45,
          maskImage: 'radial-gradient(70% 70% at 50% 50%, black 0%, transparent 100%)',
        }}
      />
      {children}
    </AbsoluteFill>
  );
};
