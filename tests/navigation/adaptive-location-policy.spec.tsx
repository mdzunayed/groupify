import { initialLocationState, nextLocationState, shouldProbeMoving } from '../../src/lib/adaptive-location-policy';

it('uses three credible stationary samples before slowing, then returns promptly for movement', () => {
  let state = initialLocationState();
  state = nextLocationState(state, 0.2, 12, 10000);
  state = nextLocationState(state, 0.3, 15, 20000);
  expect(state.mode).toBe('moving');
  state = nextLocationState(state, 0.1, 10, 70000);
  expect(state.mode).toBe('stationary');
  expect(shouldProbeMoving(state, 70000 + 179999)).toBe(false);
  expect(shouldProbeMoving(state, 70000 + 180000)).toBe(true);
  state = nextLocationState(state, 3.2, 120, 71000);
  expect(state.mode).toBe('moving');
});

it('ignores uncertain speed and prevents immediate oscillation back to stationary', () => {
  let state = initialLocationState();
  state = nextLocationState(state, 0.1, 10, 60000);
  state = nextLocationState(state, null, 10, 61000);
  expect(state.stationaryReads).toBe(0);
  state = nextLocationState(state, 0.1, 100, 62000);
  expect(state.stationaryReads).toBe(0);
  state = nextLocationState(state, 0.1, 10, 63000);
  state = nextLocationState(state, 0.1, 10, 64000);
  state = nextLocationState(state, 0.1, 10, 65000);
  expect(state.mode).toBe('stationary');
  state = nextLocationState(state, 3.1, 10, 66000);
  state = nextLocationState(state, 0.1, 10, 67000);
  state = nextLocationState(state, 0.1, 10, 68000);
  state = nextLocationState(state, 0.1, 10, 69000);
  expect(state.mode).toBe('moving');
});
