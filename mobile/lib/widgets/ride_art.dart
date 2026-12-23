import 'package:flutter_svg/flutter_svg.dart';
import 'package:material_ui/material_ui.dart';

import '../theme.dart';

/// A stable, platform-independent hash of an id, so the same ride or community always gets the same artwork.
int stableHash(String seed) {
  var hash = 0;
  for (final unit in seed.codeUnits) {
    hash = (hash * 31 + unit) & 0x7fffffff;
  }
  // Mix the bits, so ids that differ only in a few characters (such as UUIDs) still land on different art.
  hash ^= hash >> 15;
  hash = (hash * 0x2c1b3c6d) & 0x7fffffff;
  hash ^= hash >> 12;
  hash = (hash * 0x297a2d39) & 0x7fffffff;
  hash ^= hash >> 15;
  return hash;
}

/// The seven road scenes (design page 73), in the order the hash picks them.
const roadScenes = ['lake', 'alpine', 'sunrise', 'river', 'desert', 'coast', 'night'];

/// Every SVG the app ships, for the asset test.
final artAssets = [
  for (final scene in roadScenes) 'assets/art/roads/$scene.svg',
  for (final scene in roadScenes) 'assets/art/posters/hero-$scene.svg',
  'assets/art/maps/home-map-dark.svg',
  'assets/art/brand/logo-on-light.svg',
  'assets/art/brand/logo-on-dark.svg',
  'assets/art/brand/splash.svg',
  'assets/art/brand/welcome.svg',
  'assets/art/maps/home-map.svg',
  'assets/art/patches/mountain.svg',
  'assets/art/patches/city.svg',
  'assets/art/patches/weekend.svg',
  'assets/art/patches/adventure.svg',
];

/// An illustrated road with riders on it, picked by a stable hash of the ride id. Decorative: screen readers skip it.
class RideArt extends StatelessWidget {
  const RideArt({super.key, required this.seed, this.width, this.height, this.radius = 0, this.alignment = Alignment.center});
  final String seed;
  final double? width, height;
  final double radius;
  final Alignment alignment;

  static String assetFor(String seed) => 'assets/art/roads/${sceneFor(seed)}.svg';

  /// The tall poster of the same scene (design page 73), so a ride's poster always matches its card.
  static String posterFor(String seed) => 'assets/art/posters/hero-${sceneFor(seed)}.svg';

  /// A poster by scene name, for screens with no ride (Home's first day, the ended session).
  static String poster(String scene) => 'assets/art/posters/hero-$scene.svg';

  static String sceneFor(String seed) => roadScenes[stableHash(seed) % roadScenes.length];

  @override
  Widget build(BuildContext context) {
    final picture = SvgPicture.asset(assetFor(seed), width: width, height: height, fit: BoxFit.cover, alignment: alignment,
      placeholderBuilder: (_) => Container(width: width, height: height, color: AppColors.nightCard));
    return ExcludeSemantics(child: radius == 0 ? picture : ClipRRect(borderRadius: BorderRadius.circular(radius), child: picture));
  }
}

/// A decorative brand or map illustration from assets/art.
class BrandArt extends StatelessWidget {
  const BrandArt(this.asset, {super.key, this.width, this.height, this.fit = BoxFit.cover, this.alignment = Alignment.center,
    this.semanticLabel});
  final String asset;
  final double? width, height;
  final BoxFit fit;
  final Alignment alignment;

  /// Null for decoration; the logo passes "Groupify".
  final String? semanticLabel;

  @override
  Widget build(BuildContext context) {
    final picture = SvgPicture.asset(asset, width: width, height: height, fit: fit, alignment: alignment,
      excludeFromSemantics: semanticLabel == null, semanticsLabel: semanticLabel);
    return semanticLabel == null ? ExcludeSemantics(child: picture) : picture;
  }
}

// ---------- Club patches ----------

/// Patch outlines in a 64-unit box (design/groupify-artwork/patches): shield, roundel, hexagon and pennant.
const _shapes = [
  'M32 5L56 13V33C56 46 46 55 32 60C18 55 8 46 8 33V13Z',
  'M32 4a28 28 0 1 0 0 56 28 28 0 0 0 0-56z',
  'M32 4L57 18V46L32 60L7 46V18Z',
  'M10 8H54V40C54 50 44 56 32 60C20 56 10 50 10 40Z',
];

/// Field and trim colours. The first four are the reference patches' own.
const _palettes = [
  ('#143A8C', '#FFC93D'),
  ('#0D5C63', '#FF7A3D'),
  ('#7A1E3A', '#FFD9A0'),
  ('#23402A', '#F2E2B8'),
  ('#3B2A6B', '#9DBBFF'),
  ('#7A4300', '#FFD27A'),
  ('#0B0E14', '#22C55E'),
  ('#4A5362', '#FFFFFF'),
];

/// Symbols drawn in white with the trim colour as accent (`T`), centred in the 64-unit box.
const _symbols = [
  // Mountain with a sun.
  '<path d="M14 44L26 24l6 9 5-7 13 18z" fill="#fff"/><path d="M26 24l6 9-3 3-3-2-4 2-1-3zM37 26l5 6-3 2-3-2-2 0z" fill="T"/>'
      '<circle cx="43" cy="19" r="4" fill="T"/>',
  // Skyline over a bicycle.
  '<path d="M14 34h36v3H14z" fill="T"/><path d="M17 32V24h6v-5h6v7h4V14h7v12h7v6z" fill="#fff"/>'
      '<circle cx="25" cy="45" r="4.5" fill="none" stroke="#fff" stroke-width="2.200"/>'
      '<circle cx="39" cy="45" r="4.5" fill="none" stroke="#fff" stroke-width="2.200"/>'
      '<path d="M25 45l5-5h6l3 5" fill="none" stroke="#fff" stroke-width="2.200"/>',
  // Sun setting over the road.
  '<circle cx="32" cy="28" r="10" fill="T"/><path d="M14 33h36v3H14zM17 39h30v3H17z" fill="#fff"/><path d="M28 52l3-13h2l3 13z" fill="#fff"/>',
  // Compass.
  '<circle cx="32" cy="32" r="15" fill="none" stroke="T" stroke-width="2.500"/><path d="M32 19l5 13-5 13-5-13z" fill="#fff"/>'
      '<path d="M32 19l5 13H27z" fill="T"/>',
  // Wheel.
  '<circle cx="32" cy="32" r="14" fill="none" stroke="#fff" stroke-width="3"/><circle cx="32" cy="32" r="3.500" fill="T"/>'
      '<path d="M32 18v28M18 32h28M22 22l20 20M42 22L22 42" stroke="#fff" stroke-width="1.600"/>',
  // Road chevrons.
  '<path d="M20 22l12 8 12-8v6l-12 8-12-8z" fill="#fff"/><path d="M20 34l12 8 12-8v6l-12 8-12-8z" fill="T"/>',
];

/// The parts of a community's patch, all from a stable hash of its id.
({int shape, int palette, int symbol}) patchParts(String id) {
  final hash = stableHash(id);
  return (shape: hash % _shapes.length, palette: (hash ~/ _shapes.length) % _palettes.length,
    symbol: (hash ~/ (_shapes.length * _palettes.length)) % _symbols.length);
}

/// The SVG for a community's patch: its shape filled with the field colour, a trim edge, a stitched inset line and its symbol.
String patchSvg(String id) {
  final parts = patchParts(id);
  final shape = _shapes[parts.shape];
  final (field, trim) = _palettes[parts.palette];
  final symbol = _symbols[parts.symbol].replaceAll('"T"', '"$trim"');
  return '<svg xmlns="http://www.w3.org/2000/svg" width="64" height="64" viewBox="0 0 64 64">'
      '<path d="$shape" fill="$trim" stroke="$trim" stroke-width="4" stroke-linejoin="round"/>'
      '<path d="$shape" fill="$field"/>'
      '<path d="$shape" fill="none" stroke="$trim" stroke-width="1.300" stroke-dasharray="2.600 2" '
      'transform="translate(32 32) scale(.88) translate(-32 -32)"/>'
      '<g transform="translate(32 33) scale(.92) translate(-32 -32)">$symbol</g></svg>';
}

/// A community's club patch (design page 46). Its shape, colours and symbol come from the community id, so it never
/// changes. With a [name] it is labelled "`name` patch" for screen readers; without one it is decorative.
class ClubPatch extends StatelessWidget {
  const ClubPatch({super.key, required this.id, this.name, this.size = 56});
  final String id;
  final String? name;
  final double size;

  @override
  Widget build(BuildContext context) {
    final picture = SvgPicture.string(patchSvg(id), width: size, height: size, excludeFromSemantics: true);
    return name == null ? ExcludeSemantics(child: picture) : Semantics(container: true, label: '$name patch', image: true, child: picture);
  }
}
