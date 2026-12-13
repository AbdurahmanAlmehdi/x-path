import React from 'react';
import {AbsoluteFill, interpolate, useCurrentFrame} from 'remotion';
import {c, ease, mono, sans} from '../theme';
import {Backdrop} from '../ui/Backdrop';
import {Cursor} from '../ui/Cursor';
import {Headline} from '../ui/Headline';
import {progress} from '../ui/motion';
import {OsBadge, osOf} from '../ui/OsBadge';
import {StatusIcon, StatusKind} from '../ui/Status';
import {Window} from '../ui/Window';

// When each job starts and ends, in scene frames. The prepare job first waits for approval.
const APPROVE = 40;
type Job = {stage: number; name: string; runner: string; start: number; end: number; minutes: number};
const jobs: Job[] = [
  {stage: 0, name: 'Prepare prod', runner: 'This Mac', start: 50, end: 72, minutes: 0.6},
  {stage: 1, name: 'Check prod for android', runner: 'linux-builder-01', start: 72, end: 94, minutes: 0.3},
  {stage: 1, name: 'Check prod for ios', runner: 'This Mac', start: 72, end: 96, minutes: 0.4},
  {stage: 2, name: 'Build prod for android', runner: 'linux-builder-01', start: 96, end: 168, minutes: 4.9},
  {stage: 2, name: 'Build prod for ios', runner: 'This Mac', start: 96, end: 182, minutes: 6.2},
  {stage: 3, name: 'Upload prod for android', runner: 'Google Play', start: 168, end: 198, minutes: 1.1},
  {stage: 3, name: 'Upload prod for ios', runner: 'App Store', start: 182, end: 206, minutes: 1.6},
  {stage: 4, name: 'Tag prod', runner: 'This Mac', start: 206, end: 224, minutes: 0.2},
];
const stages = ['prepare', 'check', 'build', 'upload', 'finalize'];
const DONE = 224;

type LogLine = {at: number; text: string; tone?: 'cmd' | 'ok' | 'warn' | 'xp' | 'dim'};
const log: LogLine[] = [
  {at: 50, text: '[xp] step 1/7 Check out · This Mac', tone: 'xp'},
  {at: 53, text: '$ git checkout --detach a4f91b5', tone: 'cmd'},
  {at: 57, text: '[xp] step 3/7 Bump version  2.4.0+120 → 2.4.1+121', tone: 'xp'},
  {at: 62, text: '[xp] step 6/7 Release branch  release/2.4.1', tone: 'xp'},
  {at: 66, text: '$ git push origin release/2.4.1', tone: 'cmd'},
  {at: 74, text: '[xp] guard versionSync ✓  buildNumberReuse ✓  credentials ✓', tone: 'ok'},
  {at: 82, text: '[xp] guard appStoreTrain ✓  2.4.1 is open on App Store Connect', tone: 'ok'},
  {at: 97, text: '[xp] step 2/5 Build iOS · This Mac · Flutter 3.47.4', tone: 'xp'},
  {at: 101, text: '$ flutter build ipa --release --flavor prod --build-name 2.4.1 --build-number 121 --obfuscate', tone: 'cmd'},
  {at: 108, text: 'Running pod install...'},
  {at: 116, text: 'Pod installation complete!', tone: 'ok'},
  {at: 124, text: "warning: Run script build phase '[CP] Embed Pods Frameworks' will be run during every build", tone: 'warn'},
  {at: 140, text: '√ Xcode archive done. 212.4s'},
  {at: 150, text: 'Building App Store IPA...'},
  {at: 166, text: '√ Built build/ios/ipa/brew.ipa (31.8MB)', tone: 'ok'},
  {at: 174, text: '[xp] step 3/5 Archive symbols  2 files', tone: 'xp'},
  {at: 183, text: '[xp] Upload to App Store Connect · com.xpathdemo.brew', tone: 'xp'},
  {at: 190, text: 'Uploaded brew.ipa · 31.8MB · processing on App Store Connect', tone: 'dim'},
  {at: 207, text: '$ git tag v2.4.1+121 && git push origin v2.4.1+121', tone: 'cmd'},
  {at: 216, text: '[xp] Recorded release 2.4.1 (121) for prod', tone: 'ok'},
];

const toneColor = (tone?: LogLine['tone']) =>
  ({cmd: c.text, ok: c.green, warn: c.yellow, xp: c.logDim, dim: c.logDim})[tone ?? 'dim'] ?? c.logText;

const stateOf = (job: Job, frame: number): StatusKind => {
  if (job.stage === 0 && frame < APPROVE + 6) return 'gate';
  if (frame < job.start) return 'queued';
  if (frame < job.end) return 'running';
  return 'ok';
};

const minutes = (m: number) => {
  const seconds = Math.round(m * 60);
  return `${Math.floor(seconds / 60)}m ${String(seconds % 60).padStart(2, '0')}s`;
};

// 15:02:00 plus five seconds a frame from the first job on, so the log reads in order.
const clock = (at: number) => {
  const t = 15 * 3600 + 2 * 60 + Math.max(0, at - 50) * 5;
  const two = (n: number) => String(n).padStart(2, '0');
  return `${two(Math.floor(t / 3600))}:${two(Math.floor((t % 3600) / 60))}:${two(t % 60)}`;
};

const STAGE_W = 326;
const NODE_W = 282;
const NODE_H = 60;
const GRAPH_TOP = 50;

const Node: React.FC<{job: Job; frame: number; row: number}> = ({job, frame, row}) => {
  const state = stateOf(job, frame);
  const running = state === 'running';
  const elapsed = interpolate(frame, [job.start, job.end], [0, job.minutes], {
    extrapolateLeft: 'clamp',
    extrapolateRight: 'clamp',
  });
  const border =
    state === 'gate' ? c.warning : running ? c.accent : state === 'ok' ? c.border : c.borderSubtle;
  return (
    <div
      style={{
        position: 'absolute',
        left: job.stage * STAGE_W,
        top: GRAPH_TOP + row * (NODE_H + 12),
        width: NODE_W,
        height: NODE_H,
        display: 'flex',
        alignItems: 'center',
        gap: 11,
        padding: '0 14px',
        borderRadius: 7,
        border: `${running || state === 'gate' ? 1.5 : 1}px solid ${border}`,
        background: running ? c.accentContainer : state === 'gate' ? c.attentionContainer : c.raised,
        boxShadow: running ? `0 0 24px ${c.accent}33` : undefined,
        whiteSpace: 'nowrap',
        opacity: state === 'queued' ? 0.7 : 1,
      }}
    >
      <StatusIcon kind={state} size={20} />
      <div style={{display: 'flex', flexDirection: 'column', gap: 2}}>
        <span style={{fontFamily: sans, fontSize: 17, fontWeight: 600, color: c.text}}>{job.name}</span>
        <span style={{fontFamily: sans, fontSize: 14, color: c.text2}}>
          {job.runner}
          {osOf(job.runner) ? (
            <span style={{marginLeft: 7}}>
              <OsBadge os={osOf(job.runner)!} size={11} />
            </span>
          ) : null}
          {state === 'running' || state === 'ok' ? (
            <span style={{fontFamily: mono}}>{`  ${minutes(elapsed)}`}</span>
          ) : state === 'gate' ? (
            <span style={{color: c.attentionOn}}>{'  · waits for approval'}</span>
          ) : null}
        </span>
      </div>
    </div>
  );
};

const Edge: React.FC<{from: number; frame: number; doneAt: number}> = ({from, frame, doneAt}) => {
  const draw = progress(frame, doneAt, 10, ease.standard);
  const x = from * STAGE_W + NODE_W + 4;
  return (
    <svg
      style={{position: 'absolute', left: x - 4, top: GRAPH_TOP + NODE_H / 2 - 4}}
      width={STAGE_W - NODE_W}
      height={8}
    >
      <line x1={4} y1={4} x2={STAGE_W - NODE_W - 4} y2={4} stroke={c.border} strokeWidth={2} strokeDasharray="4 4" />
      <line x1={4} y1={4} x2={4 + (STAGE_W - NODE_W - 8) * draw} y2={4} stroke={c.positive} strokeWidth={2} />
    </svg>
  );
};

/** The job view of a prod release, live: approval, check, build, upload, tag. */
export const Pipeline: React.FC = () => {
  const frame = useCurrentFrame();
  const rows = new Map<number, number>();
  const placed = jobs.map((job) => {
    const row = rows.get(job.stage) ?? 0;
    rows.set(job.stage, row + 1);
    return {job, row};
  });
  const stageDone = stages.map((_, stage) => Math.max(...jobs.filter((j) => j.stage === stage).map((j) => j.end)));

  const waiting = frame < APPROVE + 6;
  const running = jobs.filter((job) => stateOf(job, frame) === 'running').length;
  const done = frame >= DONE;
  const heroColor = waiting ? c.warning : done ? c.positive : c.accent;
  const heroLabel = waiting ? 'Waiting for you' : done ? 'Uploaded' : 'Running';
  const heroIcon: StatusKind = waiting ? 'gate' : done ? 'ok' : 'running';
  const elapsedMin = interpolate(frame, [50, DONE], [0, 14.5], {extrapolateLeft: 'clamp', extrapolateRight: 'clamp'});
  const banner = 1 - progress(frame, APPROVE + 8, 12, ease.standard);
  const approvedFlash = frame >= APPROVE && frame < APPROVE + 14;
  const visibleLog = log.filter((line) => line.at <= frame).slice(-11);
  const activeJob =
    [...jobs].reverse().find((job) => frame >= job.start && (job.runner === 'This Mac' || job.runner === 'App Store')) ??
    jobs[0];
  const enter = progress(frame, 0, 20);

  return (
    <Backdrop>
      <AbsoluteFill style={{alignItems: 'center'}}>
        <Headline
          eyebrow="04 · Run"
          text="Approve once. *Watch it ship.*"
          size={58}
          width={1680}
          start={2}
          style={{marginTop: 46}}
        />
        <div
          style={{
            marginTop: 26,
            opacity: enter,
            transform: `translateY(${(1 - enter) * 40}px)`,
          }}
        >
          <Window width={1680} height={820} title="XPath — Prod release" background={c.base}>
            {/* Toolbar */}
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
              <span style={{fontFamily: sans, fontSize: 19, fontWeight: 700, color: c.text}}>Prod release</span>
              <span style={{fontFamily: sans, fontSize: 16, color: c.text2}}>xpath-demo · release/2.4.1 · a4f91b5</span>
              <div style={{flex: 1}} />
              <div style={{display: 'flex', alignItems: 'center', gap: 8, fontFamily: sans, fontSize: 16, color: heroColor}}>
                <StatusIcon kind={heroIcon} size={17} />
                {waiting ? '1 needs you' : done ? 'All jobs succeeded' : `${running} running`}
              </div>
            </div>
            {/* Hero + pipeline */}
            <div style={{padding: '22px 24px 0', position: 'relative', height: 300}}>
              <div style={{display: 'flex', alignItems: 'center', gap: 14}}>
                <StatusIcon kind={heroIcon} size={34} />
                <span style={{fontFamily: sans, fontSize: 42, fontWeight: 700, color: heroColor, letterSpacing: -1}}>
                  {heroLabel}
                </span>
                <span style={{fontFamily: mono, fontSize: 40, fontWeight: 600, color: c.text}}>2.4.1 (121)</span>
                <span style={{fontFamily: sans, fontSize: 16, color: c.text2, marginLeft: 8}}>
                  elapsed {minutes(elapsedMin)} · started 15:02
                </span>
                <div style={{flex: 1}} />
                <span style={{fontFamily: sans, fontSize: 16, color: c.text2}}>
                  {frame >= 168 ? (frame >= 182 ? '2 artifacts' : '1 artifact') : 'no artifacts yet'}
                </span>
              </div>
              <div style={{position: 'absolute', left: 24, top: 96, right: 24, height: 200}}>
                {stages.map((stage, i) => (
                  <div
                    key={stage}
                    style={{
                      position: 'absolute',
                      left: i * STAGE_W,
                      top: 18,
                      fontFamily: mono,
                      fontSize: 15,
                      fontWeight: 500,
                      letterSpacing: 1.6,
                      color: frame >= stageDone[i] ? c.positiveOn : c.text3,
                      textTransform: 'uppercase',
                    }}
                  >
                    {stage}
                  </div>
                ))}
                {stages.slice(0, -1).map((stage, i) => (
                  <Edge key={stage} from={i} frame={frame} doneAt={stageDone[i]} />
                ))}
                {placed.map(({job, row}) => (
                  <Node key={job.name} job={job} frame={frame} row={row} />
                ))}
              </div>
            </div>
            {/* Approval banner */}
            <div
              style={{
                height: 62 * banner,
                overflow: 'hidden',
                background: approvedFlash ? c.positiveContainer : c.attentionContainer,
                borderTop: `1px solid ${c.border}`,
                display: 'flex',
                alignItems: 'center',
                gap: 16,
                padding: '0 24px',
                opacity: banner,
              }}
            >
              <span style={{fontFamily: mono, fontSize: 15, fontWeight: 600, letterSpacing: 1.6, color: approvedFlash ? c.positiveOn : c.attentionOn}}>
                {approvedFlash ? 'APPROVED' : 'NEEDS YOU'}
              </span>
              <span style={{fontFamily: sans, fontSize: 18, fontWeight: 600, color: approvedFlash ? c.positiveOn : c.attentionOn}}>
                Production release 2.4.1 (121) for prod · release branch and push
              </span>
              <span style={{fontFamily: mono, fontSize: 15, color: c.text2}}>apr_5d2c19e0 · expires in 23h 59m</span>
              <div style={{flex: 1}} />
              <div
                style={{
                  fontFamily: sans,
                  fontSize: 17,
                  fontWeight: 600,
                  padding: '9px 18px',
                  borderRadius: 6,
                  background: c.warning,
                  color: '#1B1408',
                  transform: `scale(${frame >= APPROVE && frame < APPROVE + 5 ? 0.95 : 1})`,
                }}
              >
                Approve
              </div>
              <div
                style={{
                  fontFamily: sans,
                  fontSize: 17,
                  fontWeight: 600,
                  padding: '9px 18px',
                  borderRadius: 6,
                  border: `1px solid ${c.border}`,
                  color: c.text,
                  background: c.raised,
                }}
              >
                Deny…
              </div>
            </div>
            {/* Console */}
            <div style={{position: 'absolute', left: 0, right: 0, bottom: 0, top: 354 + 62 * banner, background: c.logSurface, borderTop: `1px solid ${c.border}`}}>
              <div
                style={{
                  height: 46,
                  display: 'flex',
                  alignItems: 'center',
                  gap: 10,
                  padding: '0 24px',
                  borderBottom: `1px solid ${c.borderSubtle}`,
                  fontFamily: sans,
                  fontSize: 16,
                  fontWeight: 600,
                  color: c.text,
                }}
              >
                <StatusIcon kind={stateOf(activeJob, frame)} size={17} />
                {activeJob.name} · {activeJob.runner === 'App Store' ? 'This Mac' : activeJob.runner}
                <div style={{flex: 1}} />
                <span style={{fontWeight: 500, color: c.text2}}>Follow ↓</span>
              </div>
              <div style={{padding: '10px 0'}}>
                {visibleLog.map((line, i) => {
                  const isLast = i === visibleLog.length - 1;
                  const index = log.indexOf(line);
                  return (
                    <div
                      key={line.at}
                      style={{
                        display: 'flex',
                        height: 33,
                        alignItems: 'center',
                        background: line.tone === 'warn' ? c.logStderr : isLast && !done ? c.logCurrent : undefined,
                        fontFamily: mono,
                        fontSize: 17,
                        whiteSpace: 'nowrap',
                      }}
                    >
                      <span style={{width: 64, textAlign: 'right', color: c.logDim, paddingRight: 16}}>{180 + index * 3}</span>
                      <span style={{color: c.logDim, paddingRight: 18}}>
                        {clock(line.at)}
                      </span>
                      <span style={{color: toneColor(line.tone), fontWeight: line.tone === 'cmd' ? 600 : 400}}>{line.text}</span>
                    </div>
                  );
                })}
              </div>
            </div>
            <Cursor
              path={[
                {frame: 4, x: 1100, y: 640},
                {frame: 34, x: 1500, y: 386},
                {frame: 60, x: 1500, y: 386},
                {frame: 90, x: 1760, y: 900},
              ]}
              clicks={[APPROVE]}
            />
          </Window>
        </div>
      </AbsoluteFill>
    </Backdrop>
  );
};
