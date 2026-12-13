import React from 'react';
import {AbsoluteFill, interpolate, useCurrentFrame} from 'remotion';
import {c, ease, mono, sans} from '../theme';
import {Backdrop} from '../ui/Backdrop';
import {Cursor} from '../ui/Cursor';
import {Headline} from '../ui/Headline';
import {progress} from '../ui/motion';
import {StatusIcon, StatusKind} from '../ui/Status';
import {Window} from '../ui/Window';

type Lane = {store: string; steps: string[]; at: number[]; times: string[]};
const lanes: Lane[] = [
  {
    store: 'App Store',
    steps: ['Uploaded', 'In review', 'Approved', 'Ready for sale'],
    at: [0, 26, 84, 112],
    times: ['Oct 17 15:18', 'Oct 17 19:05', 'Oct 18 07:52', 'Oct 18 08:40'],
  },
  {
    store: 'Google Play',
    steps: ['Uploaded', 'In review', 'Approved', 'Published'],
    at: [0, 16, 70, 100],
    times: ['Oct 17 15:21', 'Oct 17 18:40', 'Oct 18 06:10', 'Oct 18 08:05'],
  },
];
const LIVE = 112;
const MERGE = 140;

const stepOf = (lane: Lane, frame: number) => lane.at.filter((at) => frame >= at).length - 1;

const events = [
  {at: LIVE, icon: 'live' as StatusKind, text: 'App Store: ready for sale', source: 'App Store Connect API', time: 'Oct 18 08:40'},
  {at: 100, icon: 'live' as StatusKind, text: 'Google Play: published', source: 'Google Play API', time: 'Oct 18 08:05'},
  {at: 26, icon: 'review' as StatusKind, text: 'App Store: in review', source: 'App Store Connect API', time: 'Oct 17 19:05'},
  {at: 16, icon: 'review' as StatusKind, text: 'Google Play: in review', source: 'Google Play API', time: 'Oct 17 18:40'},
  {at: 0, icon: 'ok' as StatusKind, text: 'Uploaded to both stores', source: 'run_8c41f2a9', time: 'Oct 17 15:21'},
];

const StoreLane: React.FC<{lane: Lane; frame: number}> = ({lane, frame}) => {
  const step = stepOf(lane, frame);
  const live = step === lane.steps.length - 1;
  const fill = interpolate(frame, lane.at, lane.at.map((_, i) => i / (lane.steps.length - 1)), {
    extrapolateLeft: 'clamp',
    extrapolateRight: 'clamp',
    easing: ease.standard,
  });
  const chipKind: StatusKind = live ? 'live' : step >= 1 ? 'review' : 'ok';
  const chip = live ? lane.steps[step] : step === 2 ? 'Approved' : step === 1 ? 'In review' : 'Uploaded';
  const accent = live || step === 2 ? c.positive : c.accent;
  return (
    <div
      style={{
        flex: 1,
        border: `1px solid ${c.border}`,
        borderRadius: 8,
        background: c.raised,
        padding: '22px 26px',
      }}
    >
      <div style={{display: 'flex', alignItems: 'center', gap: 12}}>
        <span style={{fontFamily: sans, fontSize: 22, fontWeight: 700, color: c.text}}>{lane.store}</span>
        <span style={{fontFamily: mono, fontSize: 18, color: c.text2}}>2.4.1 (121)</span>
        <div style={{flex: 1}} />
        <div
          style={{
            display: 'flex',
            alignItems: 'center',
            gap: 7,
            fontFamily: sans,
            fontSize: 16,
            padding: '5px 10px',
            borderRadius: 5,
            color: live ? c.positiveOn : c.infoOn,
            background: live ? c.positiveContainer : c.infoContainer,
          }}
        >
          <StatusIcon kind={chipKind} size={16} />
          {chip}
        </div>
      </div>
      <div style={{position: 'relative', height: 92, marginTop: 26}}>
        <div style={{position: 'absolute', left: 8, right: 8, top: 7, height: 2, background: c.border}} />
        <div style={{position: 'absolute', left: 8, top: 7, height: 2, width: `calc(${fill * 100}% - ${fill * 16}px)`, background: accent}} />
        {lane.steps.map((name, i) => {
          const reached = i <= step;
          const current = i === step;
          const pop = progress(frame, lane.at[i], 10);
          const last = i === lane.steps.length - 1;
          const place: React.CSSProperties = last
            ? {right: 0, textAlign: 'right', alignItems: 'flex-end'}
            : {left: `calc(${(i / (lane.steps.length - 1)) * 100}% - ${(i / (lane.steps.length - 1)) * 16}px)`};
          return (
            <div key={name} style={{position: 'absolute', top: 0, width: 200, display: 'flex', flexDirection: 'column', ...place}}>
              <div
                style={{
                  width: 16,
                  height: 16,
                  borderRadius: 8,
                  boxSizing: 'border-box',
                  background: reached && !current ? accent : c.raised,
                  border: `2px solid ${reached ? accent : c.borderStrong}`,
                  transform: `scale(${current ? 1 + (1 - pop) * 0.6 : 1})`,
                  boxShadow: current ? `0 0 0 ${6 * pop}px ${accent}22` : undefined,
                }}
              />
              <div style={{fontFamily: sans, fontSize: 17, marginTop: 12, color: current ? accent : reached ? c.text : c.text3, fontWeight: current ? 600 : 400}}>
                {name}
              </div>
              {current ? (
                <div style={{fontFamily: mono, fontSize: 15, color: c.text2, marginTop: 4, opacity: pop}}>{lane.times[i]}</div>
              ) : null}
            </div>
          );
        })}
      </div>
      <div style={{fontFamily: sans, fontSize: 16, color: c.text2, marginTop: 8}}>{live ? 'Replaced 2.4.0' : 'Live now 2.4.0'}</div>
    </div>
  );
};

/** A release in the stores: review, approval, live in both, then merged into main. */
export const Stores: React.FC = () => {
  const frame = useCurrentFrame();
  const live = frame >= LIVE;
  const merged = frame >= MERGE + 4;
  const inReview = frame >= 16;
  const heroKind: StatusKind = merged ? 'merged' : live ? 'live' : inReview ? 'review' : 'ok';
  const heroColor = merged ? c.merged : live ? c.positive : c.infoOn;
  const heroText = merged ? 'Merged into main' : live ? 'Live on both stores' : inReview ? 'In review' : 'Uploaded';
  const minutesPassed = interpolate(frame, [0, LIVE], [0, 17 * 60 + 22], {extrapolateLeft: 'clamp', extrapolateRight: 'clamp', easing: ease.standard});
  const clockMinutes = 15 * 60 + 18 + Math.round(minutesPassed);
  const day = 17 + Math.floor(clockMinutes / (24 * 60));
  const hh = String(Math.floor((clockMinutes % (24 * 60)) / 60)).padStart(2, '0');
  const mm = String(clockMinutes % 60).padStart(2, '0');
  const enter = progress(frame, 0, 20);
  const toast = progress(frame, MERGE + 8, 14) * (1 - progress(frame, 200, 10, ease.exit));
  const mergeReady = progress(frame, LIVE, 10);

  return (
    <Backdrop glow={live ? c.positive : c.accent}>
      <AbsoluteFill style={{alignItems: 'center'}}>
        <div style={{display: 'flex', width: 1680, alignItems: 'flex-end', marginTop: 46}}>
          <Headline eyebrow="06 · Stores" text="It watches the stores *for you.*" size={58} width={1200} start={2} />
          <div style={{flex: 1}} />
          <div
            style={{
              fontFamily: mono,
              fontSize: 30,
              color: c.text,
              border: `1px solid ${c.border}`,
              background: c.raised,
              borderRadius: 10,
              padding: '10px 18px',
              display: 'flex',
              alignItems: 'center',
              gap: 14,
              opacity: progress(frame, 6, 12),
            }}
          >
            <span style={{color: frame < LIVE ? c.accent : c.text3, fontSize: 22}}>{frame < LIVE ? '▶▶' : '■'}</span>
            Oct {day} {hh}:{mm}
          </div>
        </div>
        <div style={{marginTop: 26, opacity: enter, transform: `translateY(${(1 - enter) * 40}px)`}}>
          <Window width={1680} height={820} title="XPath — Release 2.4.1 (121)" background={c.base}>
            <div
              style={{
                height: 54,
                display: 'flex',
                alignItems: 'center',
                padding: '0 24px',
                gap: 14,
                borderBottom: `1px solid ${c.borderSubtle}`,
                background: c.window,
              }}
            >
              <span style={{fontFamily: sans, fontSize: 19, fontWeight: 700, color: c.text}}>Release 2.4.1 (121)</span>
              <span style={{fontFamily: sans, fontSize: 16, color: c.text2}}>xpath-demo · prod · v2.4.1+121</span>
            </div>
            <div style={{padding: '26px 24px 0', display: 'flex', alignItems: 'flex-start'}}>
              <div>
                <div style={{display: 'flex', alignItems: 'center', gap: 14}}>
                  <StatusIcon kind={heroKind} size={34} />
                  <span style={{fontFamily: sans, fontSize: 44, fontWeight: 700, color: heroColor, letterSpacing: -1}}>{heroText}</span>
                  <span style={{fontFamily: mono, fontSize: 42, fontWeight: 600, color: c.text}}>2.4.1 (121)</span>
                </div>
                <div style={{fontFamily: mono, fontSize: 16, color: c.text2, marginTop: 10}}>
                  prod · a4f91b5 · v2.4.1+121 · release/2.4.1 → main
                </div>
              </div>
              <div style={{flex: 1}} />
              <div style={{textAlign: 'right'}}>
                <div
                  style={{
                    display: 'inline-flex',
                    alignItems: 'center',
                    gap: 10,
                    fontFamily: sans,
                    fontSize: 18,
                    fontWeight: 600,
                    padding: '11px 20px',
                    borderRadius: 7,
                    background: merged ? c.mergedContainer : mergeReady > 0 ? c.accent : c.raised,
                    color: merged ? c.merged : mergeReady > 0 ? c.onAccent : c.disabled,
                    border: `1px solid ${merged ? c.merged + '66' : mergeReady > 0 ? c.accent : c.border}`,
                    transform: `scale(${frame >= MERGE && frame < MERGE + 5 ? 0.95 : 1})`,
                    boxShadow: mergeReady > 0 && !merged ? `0 0 ${24 * mergeReady}px ${c.accent}66` : undefined,
                  }}
                >
                  <StatusIcon kind="merged" size={18} />
                  {merged ? 'Merged' : 'Merge into main'}
                </div>
                <div style={{fontFamily: sans, fontSize: 15, color: c.text2, marginTop: 10}}>
                  {merged ? 'PR #3 merged · release/2.4.1 → main' : live ? 'Both stores are live' : 'Waits for both stores to go live'}
                </div>
              </div>
            </div>
            <div style={{fontFamily: mono, fontSize: 15, letterSpacing: 1.6, color: c.text3, margin: '30px 24px 12px'}}>STORE LANES</div>
            <div style={{display: 'flex', gap: 18, padding: '0 24px'}}>
              {lanes.map((lane) => (
                <StoreLane key={lane.store} lane={lane} frame={frame} />
              ))}
            </div>
            <div style={{display: 'flex', gap: 18, padding: '18px 24px 0'}}>
              <div style={{flex: 1.2, border: `1px solid ${c.border}`, borderRadius: 8, background: c.raised, padding: '18px 22px', height: 268, overflow: 'hidden'}}>
                <div style={{fontFamily: mono, fontSize: 14, letterSpacing: 1.6, color: c.text3, marginBottom: 6}}>TIMELINE</div>
                {events
                  .filter((event) => frame >= event.at)
                  .slice(0, 4)
                  .map((event) => {
                    const p = progress(frame, event.at, 10);
                    return (
                      <div key={event.text} style={{display: 'flex', alignItems: 'flex-start', gap: 12, padding: '9px 0', opacity: p}}>
                        <div style={{marginTop: 2}}>
                          <StatusIcon kind={event.icon} size={17} />
                        </div>
                        <div style={{flex: 1}}>
                          <div style={{fontFamily: sans, fontSize: 17, color: c.text}}>{event.text}</div>
                          <div style={{fontFamily: sans, fontSize: 14, color: c.text2}}>{event.source}</div>
                        </div>
                        <div style={{fontFamily: mono, fontSize: 15, color: c.text2}}>{event.time}</div>
                      </div>
                    );
                  })}
              </div>
              <div style={{flex: 1, border: `1px solid ${c.border}`, borderRadius: 8, background: c.raised, padding: '18px 22px', height: 268}}>
                <div style={{fontFamily: mono, fontSize: 14, letterSpacing: 1.6, color: c.text3, marginBottom: 14}}>RELEASE NOTES · SINCE V2.4.0+120</div>
                <div style={{fontFamily: sans, fontSize: 17, fontWeight: 600, color: c.text}}>Features</div>
                <div style={{fontFamily: sans, fontSize: 17, color: c.text, margin: '6px 0 14px'}}>• menu: Seasonal drinks and oat milk</div>
                <div style={{fontFamily: sans, fontSize: 17, fontWeight: 600, color: c.text}}>Fixes</div>
                <div style={{fontFamily: sans, fontSize: 17, color: c.text, margin: '6px 0 18px'}}>• Fixes a crash when reordering a past order</div>
                <div style={{display: 'flex', gap: 10}}>
                  {['Copy for Slack', 'Copy for WhatsApp'].map((label) => (
                    <div key={label} style={{fontFamily: sans, fontSize: 15, fontWeight: 600, color: c.text, border: `1px solid ${c.border}`, borderRadius: 6, padding: '6px 12px'}}>
                      {label}
                    </div>
                  ))}
                </div>
              </div>
            </div>
            <div
              style={{
                position: 'absolute',
                right: 26,
                bottom: 24,
                display: 'flex',
                alignItems: 'center',
                gap: 12,
                padding: '14px 18px',
                borderRadius: 10,
                background: c.overlay,
                border: `1px solid ${c.border}`,
                boxShadow: '0 12px 40px rgba(0,0,0,0.5)',
                fontFamily: sans,
                fontSize: 17,
                color: c.text,
                opacity: toast,
                transform: `translateY(${(1 - toast) * 8}px)`,
              }}
            >
              <StatusIcon kind="merged" size={18} />
              release/2.4.1 merged into main
            </div>
            <Cursor
              path={[
                {frame: 90, x: 1200, y: 520},
                {frame: 130, x: 1560, y: 122},
                {frame: 170, x: 1560, y: 122},
              ]}
              clicks={[MERGE]}
              appear={96}
            />
          </Window>
        </div>
      </AbsoluteFill>
    </Backdrop>
  );
};
