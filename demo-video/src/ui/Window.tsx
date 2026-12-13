import React from 'react';
import {c, mono, sans} from '../theme';

/** A macOS window: traffic lights, an optional title, a 1px border and a deep shadow. */
export const Window: React.FC<{
  width: number;
  height: number;
  title?: string;
  titleFont?: 'sans' | 'mono';
  chrome?: boolean;
  background?: string;
  style?: React.CSSProperties;
  children: React.ReactNode;
}> = ({width, height, title, titleFont = 'sans', chrome = true, background = c.base, style, children}) => (
  <div
    style={{
      width,
      height,
      borderRadius: 14,
      overflow: 'hidden',
      background,
      border: `1px solid ${c.border}`,
      boxShadow:
        '0 0 0 0.5px rgba(0,0,0,0.6), 0 30px 80px rgba(0,0,0,0.55), 0 8px 24px rgba(0,0,0,0.35)',
      display: 'flex',
      flexDirection: 'column',
      position: 'relative',
      ...style,
    }}
  >
    {chrome ? (
      <div
        style={{
          height: 40,
          flexShrink: 0,
          display: 'flex',
          alignItems: 'center',
          padding: '0 16px',
          gap: 8,
          background: c.sidebar,
          borderBottom: `1px solid ${c.borderSubtle}`,
          position: 'relative',
        }}
      >
        {['#FF5F57', '#FEBC2E', '#28C840'].map((color) => (
          <div key={color} style={{width: 13, height: 13, borderRadius: 7, background: color}} />
        ))}
        {title ? (
          <div
            style={{
              position: 'absolute',
              left: 0,
              right: 0,
              textAlign: 'center',
              fontFamily: titleFont === 'mono' ? mono : sans,
              fontSize: 15,
              color: c.text2,
              fontWeight: 500,
            }}
          >
            {title}
          </div>
        ) : null}
      </div>
    ) : null}
    <div style={{flex: 1, position: 'relative', overflow: 'hidden'}}>{children}</div>
  </div>
);
