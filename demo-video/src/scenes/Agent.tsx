import React from 'react';
import {AbsoluteFill, Img, staticFile, useCurrentFrame} from 'remotion';
import {c, ease, mono, sans} from '../theme';
import {Backdrop} from '../ui/Backdrop';
import {Headline} from '../ui/Headline';
import {caretOn, progress, typed} from '../ui/motion';
import {StatusIcon} from '../ui/Status';
import {Terminal, TermLine} from '../ui/Terminal';

const ASK = 'Ship 2.4.2 of Brew to both stores.';
const ORANGE = '#D97757';

/** The prompt box of the agent's session, with the request typed into it. */
const PromptBox: React.FC<{start: number}> = ({start}) => {
  const frame = useCurrentFrame();
  const text = typed(ASK, frame, start, 40);
  return (
    <div
      style={{
        border: `1px solid ${c.borderStrong}`,
        borderRadius: 8,
        padding: '10px 16px',
        fontFamily: mono,
        fontSize: 17,
        color: c.text,
        display: 'flex',
        alignItems: 'center',
        whiteSpace: 'pre',
        height: 46,
        boxSizing: 'border-box',
        marginTop: 6,
      }}
    >
      <span style={{color: c.text3}}>{'> '}</span>
      {text}
      {text.length < ASK.length && caretOn(frame) ? (
        <span style={{display: 'inline-block', width: 10, height: 20, background: c.text, marginLeft: 1}} />
      ) : null}
    </div>
  );
};

const Bullet: React.FC<{color: string; children: React.ReactNode}> = ({color, children}) => (
  <div style={{fontFamily: mono, fontSize: 17, lineHeight: '28px', color: c.logText, whiteSpace: 'pre'}}>
    <span style={{color}}>⏺ </span>
    {children}
  </div>
);

const lines: TermLine[] = [
  {at: 6, prompt: 'npx skills add AbdurahmanAlmehdi/x-path --skill xpath-release -a claude-code -y', cps: 80},
  {at: 40, text: '◇  Installed xpath-release for Claude Code → .claude/skills/xpath-release', color: c.green},
  {at: 46, text: ''},
  {at: 50, prompt: 'claude', cps: 30},
  {at: 60, text: `✻ Claude Code  ·  MCP: xpath (xp mcp) connected`, color: ORANGE},
  {at: 62, node: <PromptBox start={66} />, height: 58},
  {at: 106, node: <Bullet color={c.text}>Skill(<span style={{color: c.text}}>xpath-release</span>)</Bullet>, height: 30},
  {
    at: 116,
    node: (
      <Bullet color={c.green}>
        <span style={{fontWeight: 600, color: c.text}}>xpath - dispatch_workflow</span>
        <span style={{color: c.logDim}}> (MCP)</span>(project: "xpath-demo", workflow: "prod-release",
      </Bullet>
    ),
    height: 28,
  },
  {at: 116, text: '    flavors: ["prod"], platforms: ["ios", "android"], bump: "patch")', color: c.logText},
  {at: 128, text: '  ⎿  run_3e9b07c15a2d8f64  waiting_for_approval  2.4.2+122', color: c.yellow},
  {at: 140, node: <Bullet color={c.text}>Dispatched 2.4.2 (122). It waits at the prod_release gate,</Bullet>, height: 28},
  {at: 140, text: "  and I can't approve gates. Approve it in XPath, or run:", color: c.logText},
  {at: 140, text: '  xp approvals approve apr_91c04e7d2b6a3f05', color: c.cyan},
];

/** Agents: the skills install, the agent dispatches over MCP, and the gate asks the owner. */
export const Agent: React.FC = () => {
  const frame = useCurrentFrame();
  const enter = progress(frame, 0, 22);
  const note = progress(frame, 154, 16) * (1 - progress(frame, 210, 10, ease.exit));
  return (
    <Backdrop>
      <AbsoluteFill>
        <div style={{position: 'absolute', left: 110, top: 0, bottom: 0, width: 470, display: 'flex', flexDirection: 'column', justifyContent: 'center'}}>
          <Headline
            eyebrow="08 · Agents"
            text="Let your agent *ship it.*"
            sub="Agent skills and an MCP server for Claude Code, Cursor and Codex. Agents dispatch and read logs. Only you approve."
            size={70}
            width={470}
            start={4}
          />
          <div style={{display: 'flex', flexWrap: 'wrap', gap: 10, marginTop: 34}}>
            {['xpath-release', 'xpath-workflows', 'xpath-setup', 'xpath-contributing'].map((skill, i) => {
              const p = progress(frame, 44 + i * 4, 12);
              return (
                <div
                  key={skill}
                  style={{
                    fontFamily: mono,
                    fontSize: 18,
                    color: c.text,
                    background: c.raised,
                    border: `1px solid ${c.border}`,
                    borderRadius: 6,
                    padding: '7px 12px',
                    opacity: p,
                    transform: `translateY(${(1 - p) * 10}px)`,
                  }}
                >
                  {skill}
                </div>
              );
            })}
          </div>
        </div>
        <div style={{position: 'absolute', left: 640, top: 190, opacity: enter, transform: `translateX(${(1 - enter) * 120}px)`}}>
          <Terminal width={1200} height={700} title="claude — ~/brew_app" lines={lines} fontSize={17} />
        </div>
        {/* The approval the agent's run raised, as XPath shows it. */}
        <div
          style={{
            position: 'absolute',
            right: 56,
            top: 54,
            width: 520,
            display: 'flex',
            gap: 16,
            padding: '18px 20px',
            borderRadius: 16,
            background: 'rgba(38,38,35,0.92)',
            border: `1px solid ${c.border}`,
            boxShadow: '0 20px 60px rgba(0,0,0,0.6)',
            opacity: note,
            transform: `translateX(${(1 - note) * 60}px)`,
          }}
        >
          <Img src={staticFile('brand/xpath-icon-dark-1024.png')} style={{width: 52, height: 52, borderRadius: 12}} />
          <div style={{flex: 1}}>
            <div style={{display: 'flex', alignItems: 'center', gap: 8, fontFamily: sans, fontSize: 17, fontWeight: 700, color: c.text}}>
              XPath
              <span style={{fontWeight: 400, color: c.text2, fontSize: 15}}>· now</span>
            </div>
            <div style={{display: 'flex', alignItems: 'center', gap: 8, fontFamily: sans, fontSize: 18, fontWeight: 600, color: c.attentionOn, marginTop: 4}}>
              <StatusIcon kind="gate" size={18} />
              Needs you: production release 2.4.2 (122)
            </div>
            <div style={{fontFamily: sans, fontSize: 16, color: c.text2, marginTop: 4}}>
              Requested by an agent · <span style={{fontFamily: mono}}>Claude (MCP token)</span>
            </div>
          </div>
        </div>
      </AbsoluteFill>
    </Backdrop>
  );
};
