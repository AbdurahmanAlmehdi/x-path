import React from 'react';
import {useCurrentFrame} from 'remotion';
import {c} from '../theme';

export type StatusKind = 'queued' | 'running' | 'ok' | 'gate' | 'failed' | 'review' | 'live' | 'merged';

/** The status glyphs of XPath (label and icon, never colour alone). */
export const StatusIcon: React.FC<{kind: StatusKind; size?: number}> = ({kind, size = 18}) => {
  const frame = useCurrentFrame();
  const s = size;
  const common = {width: s, height: s, viewBox: '0 0 20 20', fill: 'none'} as const;
  switch (kind) {
    case 'queued':
      return (
        <svg {...common}>
          <circle cx="10" cy="10" r="7.5" stroke={c.text3} strokeWidth="1.6" strokeDasharray="2.6 2.6" />
        </svg>
      );
    case 'running':
      // motion.duration.spin: one turn per second.
      return (
        <svg {...common} style={{transform: `rotate(${(frame / 30) * 360}deg)`}}>
          <circle cx="10" cy="10" r="7.5" stroke={c.accent} strokeOpacity="0.25" strokeWidth="1.8" />
          <path d="M10 2.5 A7.5 7.5 0 1 1 2.5 10" stroke={c.accent} strokeWidth="1.8" strokeLinecap="round" />
        </svg>
      );
    case 'ok':
      return (
        <svg {...common}>
          <circle cx="10" cy="10" r="7.5" stroke={c.positive} strokeWidth="1.6" />
          <path d="M6.6 10.2l2.3 2.3 4.6-4.8" stroke={c.positive} strokeWidth="1.8" strokeLinecap="round" strokeLinejoin="round" />
        </svg>
      );
    case 'failed':
      return (
        <svg {...common}>
          <circle cx="10" cy="10" r="7.5" stroke={c.negative} strokeWidth="1.6" />
          <path d="M7.4 7.4l5.2 5.2M12.6 7.4l-5.2 5.2" stroke={c.negative} strokeWidth="1.8" strokeLinecap="round" />
        </svg>
      );
    case 'gate':
      // A raised hand, the approval glyph.
      return (
        <svg {...common}>
          <path
            d="M6.5 11V6.2a1.1 1.1 0 0 1 2.2 0V10m0-.5V4.6a1.1 1.1 0 0 1 2.2 0V9.5m0-.5V5.4a1.1 1.1 0 0 1 2.2 0v5.4m0-2.2a1.1 1.1 0 0 1 2.2 0v3c0 3-2 5.2-5 5.2-2 0-3.2-.9-4.3-2.6L4.2 11.7a1.1 1.1 0 0 1 1.8-1.2l.5.7"
            stroke={c.warning}
            strokeWidth="1.5"
            strokeLinecap="round"
            strokeLinejoin="round"
          />
        </svg>
      );
    case 'review':
      return (
        <svg {...common}>
          <path d="M2 10s3-5.5 8-5.5S18 10 18 10s-3 5.5-8 5.5S2 10 2 10z" stroke={c.infoOn} strokeWidth="1.6" />
          <circle cx="10" cy="10" r="2.3" stroke={c.infoOn} strokeWidth="1.6" />
        </svg>
      );
    case 'live':
      return (
        <svg {...common}>
          <circle cx="10" cy="10" r="7.5" stroke={c.positive} strokeWidth="1.6" />
          <circle cx="10" cy="10" r="3.4" stroke={c.positive} strokeWidth="1.6" />
        </svg>
      );
    case 'merged':
      return (
        <svg {...common}>
          <circle cx="6" cy="4.5" r="2" stroke={c.merged} strokeWidth="1.6" />
          <circle cx="6" cy="15.5" r="2" stroke={c.merged} strokeWidth="1.6" />
          <circle cx="14.5" cy="10" r="2" stroke={c.merged} strokeWidth="1.6" />
          <path d="M6 6.5v7M6 6.5c0 3.2 2.5 3.5 6.5 3.5" stroke={c.merged} strokeWidth="1.6" />
        </svg>
      );
  }
};
