import React from 'react';
import {AbsoluteFill, useCurrentFrame} from 'remotion';
import {c, ease, mono} from '../theme';
import {Backdrop} from '../ui/Backdrop';
import {Headline} from '../ui/Headline';
import {progress} from '../ui/motion';
import {Shot} from '../ui/Shot';

const SHOT_LEFT = 640;

/** The window slides in from the right as the scene starts. */
const useEnterX = () => {
  const frame = useCurrentFrame();
  const p = progress(frame, 0, 22);
  return {opacity: p, transform: `translateX(${(1 - p) * 120}px)`};
};

const Layout: React.FC<{headline: React.ReactNode; children: React.ReactNode}> = ({headline, children}) => {
  const enter = useEnterX();
  return (
    <Backdrop>
      <AbsoluteFill style={{flexDirection: 'row', alignItems: 'center'}}>
        <div style={{position: 'absolute', left: 110, width: 480}}>{headline}</div>
        <div style={{position: 'absolute', left: SHOT_LEFT, ...enter}}>{children}</div>
      </AbsoluteFill>
    </Backdrop>
  );
};

const Chips: React.FC<{items: string[]; start: number}> = ({items, start}) => {
  const frame = useCurrentFrame();
  return (
    <div style={{display: 'flex', flexWrap: 'wrap', gap: 10, marginTop: 34}}>
      {items.map((item, i) => {
        const p = progress(frame, start + i * 4, 12);
        return (
          <div
            key={item}
            style={{
              fontFamily: mono,
              fontSize: 19,
              color: c.text,
              border: `1px solid ${c.border}`,
              background: c.raised,
              borderRadius: 6,
              padding: '7px 12px',
              opacity: p,
              transform: `translateY(${(1 - p) * 10}px)`,
            }}
          >
            {item}
          </div>
        );
      })}
    </div>
  );
};

/** The real app, on the demo project: what a scan finds. */
export const ProjectScan: React.FC = () => (
  <Layout
    headline={
      <>
        <Headline
          eyebrow="01 · Projects"
          text="Point it at a *repo.*"
          sub="XPath scans every app, flavor, bundle ID and version. It never writes to your code."
          size={72}
          width={480}
          start={6}
        />
        <Chips items={['brew_app', 'dev · prod', 'iOS + Android', '2.4.0 (120)']} start={44} />
      </>
    }
  >
    <Shot
      layers={[{src: 'shots/real_overview.png', from: 0}]}
      width={1380}
      camera={[
        {frame: 0, scale: 1, x: 691, y: 434},
        {frame: 40, scale: 1, x: 691, y: 434},
        {frame: 120, scale: 1.32, x: 760, y: 250},
      ]}
      highlights={[{from: 46, rect: [232, 160, 1365, 330], label: 'scan · 2 flavors · no findings'}]}
    />
  </Layout>
);

/** The real workflow builder: the visual pipeline beside its YAML. */
export const Workflows: React.FC = () => (
  <Layout
    headline={
      <Headline
        eyebrow="02 · Workflows"
        text="Pipelines you can *read.*"
        sub="Dev builds, prod releases, the merge and tests are built in. Edit them visually or as YAML."
        size={72}
        width={480}
        start={6}
      />
    }
  >
    <Shot
      layers={[{src: 'shots/real_workflows.png', from: 0}]}
      width={1380}
      camera={[
        {frame: 0, scale: 1.0, x: 691, y: 434},
        {frame: 30, scale: 1.0, x: 691, y: 434},
        {frame: 110, scale: 1.3, x: 620, y: 230},
      ]}
      highlights={[{from: 34, rect: [232, 110, 844, 250], label: 'check → build → upload'}]}
    />
  </Layout>
);

/** The real dispatch sheet: pick prod-release, see the plan and its gates, dispatch. */
export const Dispatch: React.FC = () => {
  const frame = useCurrentFrame();
  const key = progress(frame, 112, 10, ease.enter);
  const keyOut = progress(frame, 136, 8, ease.exit);
  return (
    <Layout
      headline={
        <Headline
          eyebrow="03 · Dispatch"
          text="Know what runs *before* it runs."
          sub="Every job, the machine it lands on, and the steps that wait for your approval."
          size={72}
          width={480}
          start={6}
        />
      }
    >
      <Shot
        layers={[
          {src: 'shots/real_dispatch_menu.png', from: 0},
          {src: 'shots/real_dispatch_prod.png', from: 40},
        ]}
        width={1220}
        camera={[
          {frame: 0, scale: 1.0, x: 691, y: 434},
          {frame: 20, scale: 1.5, x: 692, y: 300},
          {frame: 60, scale: 1.5, x: 692, y: 300},
          {frame: 90, scale: 1.62, x: 700, y: 440},
        ]}
        highlights={[{from: 60, rect: [434, 322, 950, 522], label: '6 jobs · 4 stages · 2 approval gates'}]}
        cursor={[
          {frame: 6, x: 560, y: 260},
          {frame: 30, x: 482, y: 186},
          {frame: 66, x: 640, y: 470},
          {frame: 104, x: 884, y: 566},
          {frame: 150, x: 884, y: 566},
        ]}
        clicks={[36, 110]}
      />
      <div
        style={{
          position: 'absolute',
          right: 60,
          bottom: 70,
          display: 'flex',
          gap: 10,
          opacity: key * (1 - keyOut),
          transform: `scale(${0.8 + key * 0.2})`,
        }}
      >
        {['⌘', '↩'].map((glyph) => (
          <div
            key={glyph}
            style={{
              width: 84,
              height: 84,
              borderRadius: 14,
              background: c.overlay,
              border: `1px solid ${c.borderStrong}`,
              boxShadow: '0 6px 0 #0b0b0a, 0 20px 40px rgba(0,0,0,0.5)',
              display: 'flex',
              alignItems: 'center',
              justifyContent: 'center',
              fontSize: 44,
              color: c.text,
              fontFamily: '-apple-system, sans-serif',
            }}
          >
            {glyph}
          </div>
        ))}
      </div>
    </Layout>
  );
};
