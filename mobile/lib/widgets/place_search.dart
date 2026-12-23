import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart';

import '../api/models.dart';
import '../theme.dart';
import 'map_imagery.dart';

/// A place that search found.
class Place {
  const Place({required this.name, required this.detail, required this.point});

  /// The place's name, or the first line of its address.
  final String name;

  /// The rest of the address, when there is one.
  final String? detail;

  final RidePoint point;
}

/// Search failed: Geoapify could not be reached or did not answer as documented.
class PlaceSearchException implements Exception {
  const PlaceSearchException();
}

/// Place search with Geoapify's address autocomplete, limited to Bangladesh (ADR-068). It uses the app's map key, so it is
/// only offered when the build has one. Each request costs one credit of the free plan's daily 3,000, so callers wait
/// for a pause in typing and need at least [minLength] characters.
class PlaceSearch {
  PlaceSearch(this.key, {http.Client? client}) : _http = client ?? http.Client();

  /// Search with this build's map key, or null when the build has none.
  static PlaceSearch? fromBuild() {
    final imagery = mapImagery;
    return imagery == null ? null : PlaceSearch(imagery.key);
  }

  final String key;
  final http.Client _http;

  static const minLength = 3;

  void close() => _http.close();

  /// The request for [text], ranked nearer [near] first. Coordinates go longitude first, as Geoapify expects.
  Uri uri(String text, {RidePoint? near}) => Uri.https('api.geoapify.com', '/v1/geocode/autocomplete', {
    'text': text,
    'filter': 'countrycode:bd',
    if (near != null) 'bias': 'proximity:${near.longitude},${near.latitude}',
    'lang': 'en',
    'limit': '5',
    'apiKey': key,
  });

  /// Up to five places for [text]. Throws [PlaceSearchException] when the search cannot be done.
  Future<List<Place>> search(String text, {RidePoint? near}) async {
    final http.Response response;
    try {
      response = await _http.get(uri(text, near: near)).timeout(const Duration(seconds: 10));
    } on Exception {
      throw const PlaceSearchException();
    }
    if (response.statusCode != 200) throw const PlaceSearchException();
    try {
      final body = jsonDecode(utf8.decode(response.bodyBytes)) as Map<String, dynamic>;
      return [
        for (final feature in body['features'] as List)
          ?_place((feature as Map<String, dynamic>)['properties'] as Map<String, dynamic>),
      ];
    } on Object {
      throw const PlaceSearchException();
    }
  }

  static Place? _place(Map<String, dynamic> properties) {
    final latitude = (properties['lat'] as num?)?.toDouble(), longitude = (properties['lon'] as num?)?.toDouble();
    String? text(String field) => switch (properties[field]) { final String value when value.trim().isNotEmpty => value.trim(), _ => null };
    final name = text('name') ?? text('address_line1') ?? text('formatted');
    if (latitude == null || longitude == null || latitude.abs() > 90 || longitude.abs() > 180 || name == null) return null;
    final rest = text('address_line2');
    return Place(name: name, detail: rest == name ? null : rest, point: RidePoint(latitude, longitude));
  }
}

/// A search field that lists places as the leader types, once typing pauses. Picking one hands it to [onPicked] and
/// clears the field.
class PlaceSearchField extends StatefulWidget {
  const PlaceSearchField({super.key, required this.search, required this.near, required this.onPicked, this.hint = 'Search places in Bangladesh',
    this.enabled = true});
  final PlaceSearch search;

  /// Where results are ranked from, such as the middle of the map.
  final RidePoint? Function() near;
  final ValueChanged<Place> onPicked;
  final String hint;
  final bool enabled;

  /// How long typing must pause before a search is sent.
  static const pause = Duration(milliseconds: 400);

  @override
  State<PlaceSearchField> createState() => _PlaceSearchFieldState();
}

enum _SearchState { idle, searching, done, failed }

class _PlaceSearchFieldState extends State<PlaceSearchField> {
  final _text = TextEditingController();
  final _focus = FocusNode();
  Timer? _wait;
  var _state = _SearchState.idle;
  var _places = const <Place>[];
  var _query = '';

  // Only the latest search may show its answer.
  var _latest = 0;

  @override
  void dispose() {
    _wait?.cancel();
    _text.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _changed(String value) {
    _wait?.cancel();
    _latest++;
    final query = value.trim();
    if (query.length < PlaceSearch.minLength) {
      setState(() { _state = _SearchState.idle; _places = const []; });
      return;
    }
    _wait = Timer(PlaceSearchField.pause, () => _run(query));
  }

  Future<void> _run(String query) async {
    final ticket = ++_latest;
    setState(() { _state = _SearchState.searching; _query = query; });
    try {
      final places = await widget.search.search(query, near: widget.near());
      if (!mounted || ticket != _latest) return;
      setState(() { _state = _SearchState.done; _places = places; });
    } on PlaceSearchException {
      if (!mounted || ticket != _latest) return;
      setState(() { _state = _SearchState.failed; _places = const []; });
    }
  }

  void _pick(Place place) {
    _wait?.cancel();
    _latest++;
    _text.clear();
    _focus.unfocus();
    setState(() { _state = _SearchState.idle; _places = const []; });
    widget.onPicked(place);
  }

  void _clear() {
    _wait?.cancel();
    _latest++;
    _text.clear();
    setState(() { _state = _SearchState.idle; _places = const []; });
  }

  @override
  Widget build(BuildContext context) {
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      TextField(
        controller: _text,
        focusNode: _focus,
        enabled: widget.enabled,
        onChanged: _changed,
        textInputAction: TextInputAction.search,
        onSubmitted: (value) {
          final query = value.trim();
          if (query.length >= PlaceSearch.minLength) {
            _wait?.cancel();
            _run(query);
          }
        },
        decoration: InputDecoration(
          hintText: widget.hint,
          fillColor: context.colors.surface,
          prefixIcon: const Icon(Icons.search),
          suffixIcon: _state == _SearchState.searching
              ? const Padding(padding: EdgeInsets.all(14), child: SizedBox.square(dimension: 20, child: CircularProgressIndicator(strokeWidth: 2)))
              : _text.text.isEmpty ? null : IconButton(tooltip: 'Clear search', onPressed: _clear, icon: const Icon(Icons.close)),
        ),
      ),
      if (_state == _SearchState.failed) Padding(padding: const EdgeInsets.only(top: Space.sm), child: Row(children: [
        Expanded(child: Text('Search is not available right now. Check the connection, or tap the map instead.', style: context.type.muted)),
        TextButton(onPressed: () => _run(_query), child: const Text('Try again')),
      ])),
      if (_state == _SearchState.done && _places.isEmpty) Padding(padding: const EdgeInsets.only(top: Space.sm),
        child: Text('No places in Bangladesh match “$_query”.', style: context.type.muted)),
      if (_state == _SearchState.done && _places.isNotEmpty) Padding(padding: const EdgeInsets.only(top: Space.sm), child: Material(
        color: context.colors.surface,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(Radii.md), side: BorderSide(color: context.colors.border)),
        clipBehavior: Clip.antiAlias,
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          for (final place in _places) ListTile(
            leading: const Icon(Icons.place_outlined, color: AppColors.brand),
            title: Text(place.name, style: AppText.label),
            subtitle: place.detail == null ? null : Text(place.detail!, style: context.type.caption),
            onTap: widget.enabled ? () => _pick(place) : null,
          ),
          // The free plan asks for "Powered by Geoapify" beside what it provides; the places come from OpenStreetMap.
          Padding(padding: EdgeInsets.fromLTRB(Space.lg, Space.xs, Space.lg, Space.md),
            child: Text('Powered by Geoapify · © OpenStreetMap contributors', style: context.type.caption)),
        ]),
      )),
    ]);
  }
}
