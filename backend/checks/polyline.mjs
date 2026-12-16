/** Encodes [latitude, longitude] pairs as a polyline with six decimal places, as the app sends road routes. */
export function encode(points) {
  const last = [0, 0];
  let text = "";
  for (const point of points) {
    for (const axis of [0, 1]) {
      const value = Math.round(point[axis] * 1e6);
      const delta = value - last[axis];
      last[axis] = value;
      let rest = delta < 0 ? -2 * delta - 1 : 2 * delta;
      while (rest >= 32) { text += String.fromCharCode(32 + (rest % 32) + 63); rest = Math.floor(rest / 32); }
      text += String.fromCharCode(rest + 63);
    }
  }
  return text;
}

/** A straight two-point road leg between two route points. */
export function leg(from, to, distanceMeters = 1200) {
  return { distanceMeters, points: encode([[from.latitude, from.longitude], [to.latitude, to.longitude]]) };
}
