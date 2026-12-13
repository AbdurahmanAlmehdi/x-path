import React from 'react';
import {Composition} from 'remotion';
import {DURATION, XPathDemo} from './XPathDemo';
import './theme';

export const Root: React.FC = () => (
  <Composition id="XPathDemo" component={XPathDemo} durationInFrames={DURATION} fps={30} width={1920} height={1080} />
);
