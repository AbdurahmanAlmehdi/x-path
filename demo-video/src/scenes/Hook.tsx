import React from 'react';
import {AbsoluteFill, interpolate, useCurrentFrame} from 'remotion';
import {c, ease, mono, sans} from '../theme';
import {Backdrop} from '../ui/Backdrop';
import {progress} from '../ui/motion';

const chores = [
  '$ flutter build ipa --release --flavor prod',
  'Xcode › Organizer › Distribute App…',
  '$ flutter build appbundle --flavor prod',
  'drag app-prod-release.aab into Play Console',
  'bump pubspec 2.4.0+120 → 2.4.1+121',
  '$ git tag v2.4.1+121 && git push --tags',
  'refresh App Store Connect… again',
  'refresh Play Console… again',
];

/** The pain: a release done by hand, one chore at a time, then struck out. */
export const Hook: React.FC = () => {
  const frame = useCurrentFrame();
  const exit = progress(frame, 92, 16, ease.exit);
  return (
    <Backdrop glow={c.negative}>
      <AbsoluteFill
        style={{
          flexDirection: 'row',
          alignItems: 'center',
          padding: '0 120px',
          gap: 90,
          opacity: 1 - exit,
          transform: `scale(${1 - exit * 0.04})`,
        }}
      >
        <div style={{width: 640}}>
          <div
            style={{
              fontFamily: mono,
              fontSize: 20,
              letterSpacing: 2.4,
              color: c.negative,
              textTransform: 'uppercase',
              marginBottom: 18,
              opacity: progress(frame, 0, 12),
            }}
          >
            Release day
          </div>
          <div
            style={{
              fontFamily: sans,
              fontSize: 76,
              fontWeight: 600,
              lineHeight: 1.05,
              letterSpacing: -2,
              color: c.text,
            }}
          >
            {['Shipping', 'a', 'Flutter', 'app', 'is', 'still', 'a', 'checklist.'].map((word, i) => {
              const p = progress(frame, 4 + i * 3, 16);
              return (
                <span
                  key={i}
                  style={{
                    display: 'inline-block',
                    marginRight: 18,
                    opacity: p,
                    transform: `translateY(${(1 - p) * 30}px)`,
                    color: word === 'checklist.' ? c.negative : undefined,
                  }}
                >
                  {word}
                </span>
              );
            })}
          </div>
        </div>
        <div
          style={{
            flex: 1,
            background: c.logSurface,
            border: `1px solid ${c.border}`,
            borderRadius: 14,
            padding: '26px 30px',
            boxShadow: '0 30px 80px rgba(0,0,0,0.5)',
            transform: `rotate(${interpolate(frame, [0, 110], [-1.2, 0.4])}deg)`,
          }}
        >
          {chores.map((chore, i) => {
            const appear = 6 + i * 6;
            const strike = progress(frame, 52 + i * 4, 10, ease.standard);
            const p = progress(frame, appear, 10);
            return (
              <div
                key={chore}
                style={{
                  position: 'relative',
                  display: 'flex',
                  alignItems: 'center',
                  gap: 16,
                  height: 58,
                  opacity: p * (1 - strike * 0.55),
                  transform: `translateX(${(1 - p) * 40}px)`,
                }}
              >
                <div
                  style={{
                    width: 22,
                    height: 22,
                    borderRadius: 5,
                    border: `2px solid ${strike > 0.5 ? c.negative : c.borderStrong}`,
                    flexShrink: 0,
                  }}
                />
                <div style={{fontFamily: mono, fontSize: 26, color: c.logText, whiteSpace: 'nowrap'}}>
                  {chore}
                </div>
                <div
                  style={{
                    position: 'absolute',
                    left: 36,
                    top: 29,
                    height: 3,
                    borderRadius: 2,
                    background: c.negative,
                    width: `${strike * 88}%`,
                  }}
                />
              </div>
            );
          })}
        </div>
      </AbsoluteFill>
    </Backdrop>
  );
};
