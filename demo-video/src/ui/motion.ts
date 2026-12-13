import {interpolate, spring, useCurrentFrame, useVideoConfig} from 'remotion';
import {ease} from '../theme';

/** 0 → 1 over [start, start + duration] frames, with the enter easing. */
export const progress = (
  frame: number,
  start: number,
  duration: number,
  easing = ease.enter,
) =>
  interpolate(frame, [start, start + duration], [0, 1], {
    extrapolateLeft: 'clamp',
    extrapolateRight: 'clamp',
    easing,
  });

/** A soft spring that starts at [delay]. */
export const useSpring = (delay = 0, damping = 200, durationInFrames?: number) => {
  const frame = useCurrentFrame();
  const {fps} = useVideoConfig();
  return spring({frame: frame - delay, fps, config: {damping}, durationInFrames});
};

/** The first characters of [text] typed at [cps] characters per second from [start]. */
export const typed = (text: string, frame: number, start: number, cps = 38, fps = 30) => {
  const count = Math.floor(((frame - start) / fps) * cps);
  return text.slice(0, Math.max(0, Math.min(text.length, count)));
};

/** Whether the caret blinks on at [frame]. */
export const caretOn = (frame: number) => Math.floor(frame / 15) % 2 === 0;

/** Rise + fade style for an element entering at [start]. */
export const rise = (frame: number, start: number, distance = 24, duration = 18) => {
  const p = progress(frame, start, duration);
  return {opacity: p, transform: `translateY(${(1 - p) * distance}px)`};
};
