import React from 'react';
import {AbsoluteFill, useCurrentFrame} from 'remotion';
import {c, mono, sans} from '../theme';
import {Backdrop} from '../ui/Backdrop';
import {Headline} from '../ui/Headline';
import {progress} from '../ui/motion';
import {Os, OsBadge} from '../ui/OsBadge';
import {StatusIcon} from '../ui/Status';
import {Terminal, TermLine} from '../ui/Terminal';
import {Window} from '../ui/Window';

// The output follows tool/release/linux/install.sh and `xp runner pair` (apps/xp/lib/src/runner/runner_command.dart).
const ENGINE = 'https://mac.tailnet.ts.net';
const RUNNER_TIMES = {install: 8, pair: 44, service: 82};
const lines: TermLine[] = [
  {at: RUNNER_TIMES.install, prompt: 'curl -fsSL https://xpath.abdurahman.ly/install | sh -s -- --runner --with-android', cps: 110, promptGlyph: '~'},
  {at: 34, text: 'The Android SDK is in /home/ci/Android/Sdk.', color: c.logDim},
  {at: 36, text: ''},
  {at: RUNNER_TIMES.pair, prompt: `xp runner pair --engine ${ENGINE} --token xpp_••••••••••••`, cps: 110, promptGlyph: '~'},
  {at: 68, text: 'Paired as the runner "linux-builder-01" (rnr_4be19c07d2a85f31)', color: c.green},
  {at: 68, text: `of ${ENGINE}. Start it: xp runner start`, color: c.green},
  {at: 72, text: ''},
  {at: RUNNER_TIMES.service, prompt: 'xp runner install-service', cps: 80, promptGlyph: '~'},
];

const PAIRED = 92;
const LEASED = 112;

type Row = {name: string; os: Os; arch: string; caps: string[]; slots: number; at: number};
const rows: Row[] = [
  {name: 'This Mac', os: 'macOS', arch: 'arm64', caps: ['ios-sign', 'android', 'flutter'], slots: 3, at: 70},
  {name: 'mac-mini', os: 'macOS', arch: 'arm64', caps: ['ios-sign', 'android', 'flutter'], slots: 3, at: 76},
  {name: 'linux-builder-01', os: 'Linux', arch: 'Ubuntu x64', caps: ['android', 'flutter'], slots: 4, at: PAIRED},
];

const job = (row: Row, frame: number): string | null => {
  if (row.name === 'This Mac') return 'Build prod for ios';
  if (row.name === 'linux-builder-01' && frame >= LEASED) return 'Build prod for android';
  return null;
};

const COLS = '300px 210px 330px 90px 1fr';

const RunnerRow: React.FC<{row: Row; frame: number}> = ({row, frame}) => {
  const p = progress(frame, row.at, 16);
  const current = job(row, frame);
  const isNew = row.name === 'linux-builder-01';
  const glow = isNew ? progress(frame, PAIRED, 10) * (1 - progress(frame, LEASED + 20, 30)) : 0;
  const busy = current ? 1 : 0;
  return (
    <div
      style={{
        display: 'grid',
        gridTemplateColumns: COLS,
        alignItems: 'center',
        height: 74,
        padding: '0 26px',
        borderBottom: `1px solid ${c.borderSubtle}`,
        background: isNew && current ? c.accentContainer : glow > 0 ? `${c.positive}14` : undefined,
        boxShadow: isNew && current ? `inset 3px 0 0 ${c.accent}` : glow > 0 ? `inset 3px 0 0 ${c.positive}` : undefined,
        opacity: p,
        transform: `translateY(${(1 - p) * 26}px)`,
      }}
    >
      <div style={{display: 'flex', alignItems: 'center', gap: 12}}>
        <span style={{width: 10, height: 10, borderRadius: 5, background: c.positive, boxShadow: `0 0 8px ${c.positive}88`}} />
        <span style={{fontFamily: mono, fontSize: 19, fontWeight: 600, color: c.text}}>{row.name}</span>
      </div>
      <div style={{display: 'flex', alignItems: 'center', gap: 10}}>
        <OsBadge os={row.os} size={14} />
        <span style={{fontFamily: sans, fontSize: 16, color: c.text2}}>{row.arch}</span>
      </div>
      <div style={{display: 'flex', gap: 8}}>
        {row.caps.map((cap) => (
          <span
            key={cap}
            style={{fontFamily: mono, fontSize: 14, color: c.text2, border: `1px solid ${c.border}`, borderRadius: 5, padding: '4px 8px'}}
          >
            {cap}
          </span>
        ))}
      </div>
      <span style={{fontFamily: mono, fontSize: 17, color: busy ? c.text : c.text3}}>{`${busy}/${row.slots}`}</span>
      <div style={{display: 'flex', alignItems: 'center', gap: 10, fontFamily: sans, fontSize: 17}}>
        {current ? (
          <>
            <StatusIcon kind="running" size={18} />
            <span style={{color: c.text}}>{current}</span>
          </>
        ) : (
          <span style={{color: glow > 0 ? c.positiveOn : c.text3}}>{glow > 0 ? 'Online · just paired' : 'Online · idle'}</span>
        )}
      </div>
    </div>
  );
};

/** Self-hosted runners: a Linux box joins in one command and takes the Android build. */
export const Runners: React.FC = () => {
  const frame = useCurrentFrame();
  const term = progress(frame, 0, 22);
  const list = progress(frame, 60, 20);
  return (
    <Backdrop glow={c.positive}>
      <AbsoluteFill>
        <div style={{position: 'absolute', left: 110, top: 0, bottom: 0, width: 470, display: 'flex', flexDirection: 'column', justifyContent: 'center'}}>
          <Headline
            eyebrow="05 · Runners"
            text="Your machines. *Your runners.*"
            sub="One command turns a Linux box into an Android build machine. iOS builds go to your Mac. Runners dial out, so you open no ports."
            size={70}
            width={470}
            start={4}
          />
          <div style={{display: 'flex', flexWrap: 'wrap', gap: 10, marginTop: 34}}>
            {['Debian · Ubuntu', 'Docker image', 'No open ports'].map((chip, i) => {
              const p = progress(frame, 44 + i * 4, 12);
              return (
                <div
                  key={chip}
                  style={{
                    fontFamily: mono,
                    fontSize: 19,
                    color: c.positiveOn,
                    background: c.positiveContainer,
                    border: `1px solid ${c.positive}44`,
                    borderRadius: 6,
                    padding: '7px 12px',
                    opacity: p,
                    transform: `translateY(${(1 - p) * 10}px)`,
                  }}
                >
                  {chip}
                </div>
              );
            })}
          </div>
        </div>
        <div style={{position: 'absolute', left: 640, top: 150, opacity: term, transform: `translateX(${(1 - term) * 120}px)`}}>
          <Terminal width={1200} height={330} title="ssh — linux-builder-01" lines={lines} fontSize={17} />
        </div>
        <div style={{position: 'absolute', left: 640, top: 514, opacity: list, transform: `translateY(${(1 - list) * 40}px)`}}>
          <Window width={1200} height={330} title="XPath — Runners" background={c.base}>
            <div
              style={{
                display: 'grid',
                gridTemplateColumns: COLS,
                height: 44,
                alignItems: 'center',
                padding: '0 26px',
                borderBottom: `1px solid ${c.border}`,
                background: c.window,
                fontFamily: mono,
                fontSize: 13,
                letterSpacing: 1.4,
                textTransform: 'uppercase',
                color: c.text3,
              }}
            >
              <span>Runner</span>
              <span>Machine</span>
              <span>Can build</span>
              <span>Slots</span>
              <span>Now</span>
            </div>
            {rows.map((row) => (
              <RunnerRow key={row.name} row={row} frame={frame} />
            ))}
          </Window>
        </div>
      </AbsoluteFill>
    </Backdrop>
  );
};
