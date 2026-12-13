import React from 'react';
import {Audio} from '@remotion/media';
import {AbsoluteFill, staticFile} from 'remotion';
import {linearTiming, springTiming, TransitionSeries} from '@remotion/transitions';
import {fade} from '@remotion/transitions/fade';
import {slide} from '@remotion/transitions/slide';
import {Agent} from './scenes/Agent';
import {Cli} from './scenes/Cli';
import {Features} from './scenes/Features';
import {Hook} from './scenes/Hook';
import {LogoReveal} from './scenes/LogoReveal';
import {Outro} from './scenes/Outro';
import {Pipeline} from './scenes/Pipeline';
import {Runners} from './scenes/Runners';
import {Dispatch, ProjectScan, Workflows} from './scenes/RealShots';
import {Stores} from './scenes/Stores';

const T = 14;
const scenes: {component: React.FC; frames: number; enter: 'fade' | 'slide'}[] = [
  {component: Hook, frames: 110, enter: 'fade'},
  {component: LogoReveal, frames: 90, enter: 'fade'},
  {component: ProjectScan, frames: 140, enter: 'fade'},
  {component: Workflows, frames: 120, enter: 'slide'},
  {component: Dispatch, frames: 150, enter: 'slide'},
  {component: Pipeline, frames: 245, enter: 'fade'},
  {component: Runners, frames: 165, enter: 'slide'},
  {component: Stores, frames: 200, enter: 'slide'},
  {component: Cli, frames: 165, enter: 'fade'},
  {component: Agent, frames: 210, enter: 'slide'},
  {component: Features, frames: 135, enter: 'fade'},
  {component: Outro, frames: 130, enter: 'fade'},
];

export const DURATION = scenes.reduce((sum, scene) => sum + scene.frames, 0) - T * (scenes.length - 1);

/** The whole demo, about 57 seconds at 30 fps. */
export const XPathDemo: React.FC = () => (
  <AbsoluteFill>
    <Audio src={staticFile('audio/soundtrack.wav')} />
    <TransitionSeries>
    {scenes.flatMap(({component: Scene, frames, enter}, i) => [
      i === 0 ? null : (
        <TransitionSeries.Transition
          key={`t${i}`}
          presentation={enter === 'slide' ? slide({direction: 'from-right'}) : fade()}
          timing={
            enter === 'slide'
              ? springTiming({config: {damping: 200}, durationInFrames: T})
              : linearTiming({durationInFrames: T})
          }
        />
      ),
      <TransitionSeries.Sequence key={`s${i}`} durationInFrames={frames} premountFor={30}>
        <Scene />
      </TransitionSeries.Sequence>,
    ])}
    </TransitionSeries>
  </AbsoluteFill>
);
