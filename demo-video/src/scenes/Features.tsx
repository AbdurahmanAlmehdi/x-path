import React from 'react';
import {AbsoluteFill, useCurrentFrame} from 'remotion';
import {c, mono, sans} from '../theme';
import {Backdrop} from '../ui/Backdrop';
import {Headline} from '../ui/Headline';
import {progress} from '../ui/motion';

const stroke = {fill: 'none', stroke: c.accent, strokeWidth: 1.7, strokeLinecap: 'round', strokeLinejoin: 'round'} as const;

const icons: Record<string, React.ReactNode> = {
  dashboard: (
    <>
      <rect x="3" y="4" width="18" height="16" rx="2" {...stroke} />
      <path d="M3 8.5h18M8 8.5V20" {...stroke} />
    </>
  ),
  docker: (
    <>
      <path d="M12 2.8l8 4.4v9.6l-8 4.4-8-4.4V7.2z" {...stroke} />
      <path d="M4 7.2l8 4.4 8-4.4M12 11.6v9.6" {...stroke} />
    </>
  ),
  tests: (
    <>
      <path d="M9 3.5h6M10 3.5v6L4.6 18.2A1.6 1.6 0 0 0 6 20.5h12a1.6 1.6 0 0 0 1.4-2.3L14 9.5v-6" {...stroke} />
      <path d="M7.5 14.5h9" {...stroke} />
    </>
  ),
  keys: (
    <>
      <circle cx="8" cy="15" r="4.5" {...stroke} />
      <path d="M11.2 11.8L20 3m-4 4l2.5 2.5M14 9l2 2" {...stroke} />
    </>
  ),
  stores: (
    <>
      <path d="M4 8h16l-1.3 11.2a1.6 1.6 0 0 1-1.6 1.3H6.9a1.6 1.6 0 0 1-1.6-1.3z" {...stroke} />
      <path d="M8.5 8V6.5a3.5 3.5 0 0 1 7 0V8" {...stroke} />
    </>
  ),
  gates: (
    <>
      <path d="M12 2.8l7.5 3v6c0 4.6-3.2 8-7.5 9.4-4.3-1.4-7.5-4.8-7.5-9.4v-6z" {...stroke} />
      <path d="M8.8 12l2.2 2.2 4.4-4.6" {...stroke} />
    </>
  ),
};

const tiles = [
  {icon: 'dashboard', title: 'Web dashboard', body: 'The engine serves it. Every release in a browser, with people and roles.', tag: 'xp_web'},
  {icon: 'docker', title: 'Engine on a server', body: 'Run the engine on a Linux box or in Docker. Same clients, same API.', tag: 'ghcr.io · xpath'},
  {icon: 'tests', title: 'Test baselines', body: 'New failures, shown against the last green run of main.', tag: 'test'},
  {icon: 'keys', title: 'Checked credentials', body: 'Verified daily and before each build. Secrets stay in your Keychain.', tag: 'Keychain'},
  {icon: 'stores', title: 'Stores and testers', body: 'App Store Connect, Google Play and Firebase App Distribution.', tag: 'ASC · Play · Firebase'},
  {icon: 'gates', title: 'Safe by default', body: 'Prod releases, pushes, merges and deletes wait for a human.', tag: 'gates'},
];

/** The rest of what ships in 1.0, as a grid. */
export const Features: React.FC = () => {
  const frame = useCurrentFrame();
  return (
    <Backdrop>
      <AbsoluteFill style={{alignItems: 'center', justifyContent: 'center'}}>
        <Headline
          eyebrow="And more"
          text="Everything a release needs. *Nothing in the cloud.*"
          size={62}
          width={1600}
          align="center"
          start={2}
        />
        <div style={{display: 'grid', gridTemplateColumns: 'repeat(3, 520px)', gap: 24, marginTop: 56}}>
          {tiles.map((tile, i) => {
            const p = progress(frame, 16 + i * 5, 18);
            return (
              <div
                key={tile.title}
                style={{
                  background: c.raised,
                  border: `1px solid ${c.border}`,
                  borderRadius: 12,
                  padding: '26px 28px',
                  height: 214,
                  boxSizing: 'border-box',
                  opacity: p,
                  transform: `translateY(${(1 - p) * 36}px) scale(${0.96 + p * 0.04})`,
                }}
              >
                <div style={{display: 'flex', alignItems: 'center', gap: 14}}>
                  <div
                    style={{
                      width: 46,
                      height: 46,
                      borderRadius: 10,
                      background: c.accentContainer,
                      display: 'flex',
                      alignItems: 'center',
                      justifyContent: 'center',
                    }}
                  >
                    <svg width={26} height={26} viewBox="0 0 24 24">
                      {icons[tile.icon]}
                    </svg>
                  </div>
                  <div style={{fontFamily: sans, fontSize: 26, fontWeight: 600, color: c.text}}>{tile.title}</div>
                </div>
                <div style={{fontFamily: sans, fontSize: 20, lineHeight: 1.45, color: c.text2, marginTop: 16}}>{tile.body}</div>
                <div style={{fontFamily: mono, fontSize: 15, color: c.text3, marginTop: 14}}>{tile.tag}</div>
              </div>
            );
          })}
        </div>
      </AbsoluteFill>
    </Backdrop>
  );
};
