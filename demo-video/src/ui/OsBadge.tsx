import React from 'react';
import {c, mono} from '../theme';

export type Os = 'macOS' | 'Linux';

/** The machine a runner runs on, as a small label (text, not a vendor logo). */
export const OsBadge: React.FC<{os: Os; size?: number}> = ({os, size = 12}) => {
  const linux = os === 'Linux';
  return (
    <span
      style={{
        display: 'inline-block',
        fontFamily: mono,
        fontSize: size,
        fontWeight: 500,
        lineHeight: 1,
        letterSpacing: 0.4,
        padding: `${size * 0.3}px ${size * 0.55}px`,
        borderRadius: size * 0.4,
        color: linux ? c.positiveOn : c.text2,
        background: linux ? c.positiveContainer : c.overlay,
        border: `1px solid ${linux ? `${c.positive}55` : c.border}`,
        verticalAlign: 'middle',
      }}
    >
      {os}
    </span>
  );
};

/** The OS of the sample runners; store "runners" such as App Store have none. */
export const osOf = (runner: string): Os | undefined =>
  runner === 'linux-builder-01' ? 'Linux' : runner === 'This Mac' || runner === 'mac-mini' ? 'macOS' : undefined;
