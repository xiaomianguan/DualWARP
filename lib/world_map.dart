import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/services.dart';
import 'package:forui/forui.dart';
import 'package:material_ui/material_ui.dart';

class ExitMap extends StatefulWidget {
  const ExitMap({required this.exit, super.key});

  final String? exit;

  @override
  State<ExitMap> createState() => _ExitMapState();
}

class _ExitMapState extends State<ExitMap> with TickerProviderStateMixin {
  static const _overview = _Camera(Offset(-10, -27), 1);
  static Future<_MapData> get _data => _loadedMap ??= _MapData.load();
  static Future<_MapData>? _loadedMap;

  late final _motion = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 850),
    value: 1,
  );
  late final _ripples = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 5500),
  );
  _MapData? _map;
  _Camera _from = _overview;
  _Camera _to = _overview;
  Offset? _pin;
  String? _checkedExit;
  String? _lookedUpExit;
  Offset? _lookedUpPosition;
  HttpClient? _lookup;

  _Camera get _current => _Camera.lerp(
    _from,
    _to,
    Curves.easeInOutCubicEmphasized.transform(_motion.value),
  );

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    try {
      final map = await _data;
      if (!mounted) return;
      setState(() => _map = map);
      _updateExit();
    } on FlutterError {
      // The map remains decorative if the bundle cannot load.
    }
  }

  @override
  void didUpdateWidget(ExitMap oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.exit != oldWidget.exit) _updateExit();
  }

  void _updateExit() {
    final map = _map;
    if (map == null) return;
    final exit = widget.exit;
    if (exit == _checkedExit) return;
    _checkedExit = exit;
    _lookup?.close(force: true);
    _lookup = null;
    final parts = exit?.split(' · ');
    final country = parts?.length == 2 ? parts!.first : null;
    final ip = InternetAddress.tryParse(parts?.last ?? '');
    if (exit == _lookedUpExit && _lookedUpPosition != null) {
      _focus(_lookedUpPosition);
      return;
    }
    _focus(map.countries[country]);
    if (exit != null && ip != null) unawaited(_lookupCity(exit, ip, country));
  }

  Future<void> _lookupCity(
    String exit,
    InternetAddress ip,
    String? country,
  ) async {
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 5);
    _lookup = client;
    try {
      final url = Uri.https('ipwho.is', '/${ip.address}', {
        'fields': 'success,country_code,latitude,longitude',
      });
      final request = await client.getUrl(url);
      request.followRedirects = false;
      final response = await request.close().timeout(
        const Duration(seconds: 5),
      );
      if (response.statusCode != HttpStatus.ok) return;
      final body = await utf8.decoder
          .bind(response)
          .join()
          .timeout(const Duration(seconds: 5));
      final data = jsonDecode(body) as Map<String, dynamic>;
      if (data['success'] != true ||
          (country != null && country != data['country_code']) ||
          data['longitude'] is! num ||
          data['latitude'] is! num) {
        return;
      }
      final lon = (data['longitude'] as num).toDouble();
      final lat = (data['latitude'] as num).toDouble();
      if (!lon.isFinite || !lat.isFinite || lon.abs() > 180 || lat.abs() > 90) {
        return;
      }
      if (!mounted || widget.exit != exit || _lookup != client) return;
      _lookedUpExit = exit;
      _lookedUpPosition = Offset(lon, -lat);
      _focus(_lookedUpPosition);
    } on IOException {
      // The offline country position remains visible.
    } on TimeoutException {
      // A slow geolocation service must not affect the VPN.
    } on FormatException {
      // Keep the offline position for an invalid response.
    } on TypeError {
      // Keep the offline position for an unexpected response shape.
    } finally {
      client.close(force: true);
      if (_lookup == client) _lookup = null;
    }
  }

  void _focus(Offset? pin) {
    if (_pin == pin) return;
    final oldCamera = _current;
    final reducedMotion = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    setState(() {
      _pin = pin;
      _from = oldCamera;
      _to = pin == null ? _overview : _Camera(pin, 1.85);
    });
    if (reducedMotion) {
      _motion.value = 1;
    } else {
      _motion.forward(from: 0);
    }
    if (pin == null || reducedMotion) {
      _ripples.stop();
    } else if (!_ripples.isAnimating) {
      _ripples.repeat();
    }
  }

  @override
  void dispose() {
    _lookup?.close(force: true);
    _motion.dispose();
    _ripples.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final reducedMotion = MediaQuery.disableAnimationsOf(context);
    return ClipRect(
      child: ExcludeSemantics(
        child: Stack(
          fit: StackFit.expand,
          children: [
            RepaintBoundary(
              child: AnimatedBuilder(
                animation: _motion,
                builder: (_, _) => CustomPaint(
                  painter: _Dots(
                    map: _map,
                    camera: _current,
                    dots: theme.colors.foreground,
                    pixelRatio: MediaQuery.devicePixelRatioOf(context),
                  ),
                ),
              ),
            ),
            if (_pin case final pin?)
              RepaintBoundary(
                child: AnimatedBuilder(
                  animation: Listenable.merge([_motion, _ripples]),
                  builder: (_, _) => CustomPaint(
                    painter: _Marker(
                      camera: _current,
                      pin: pin,
                      pulse: reducedMotion ? null : _ripples.value,
                      color: theme.colors.brightness == Brightness.dark
                          ? const Color(0xffffffff)
                          : const Color(0xff000000),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _Camera {
  const _Camera(this.center, this.zoom);

  final Offset center;
  final double zoom;

  double scale(Size size) =>
      math.max(size.width / 200, size.height / 141) * zoom;

  Offset anchor(Size size) {
    final wide = size.width >= 620 && size.width > size.height;
    return Offset(size.width * (wide ? 0.39 : 0.5), size.height * 0.41);
  }

  static _Camera lerp(_Camera a, _Camera b, double t) => _Camera(
    Offset.lerp(a.center, b.center, t)!,
    a.zoom + (b.zoom - a.zoom) * t,
  );
}

class _MapData {
  const _MapData(this.land, this.countries);
  static const columns = 1200;
  static const rows = 550;
  static const step = 0.3;

  final Uint8List land;
  final Map<String, Offset> countries;

  static Future<_MapData> load() async {
    final bytes = await rootBundle.load('assets/map/land.bin');
    final labels = jsonDecode(
      await rootBundle.loadString('assets/map/countries.json'),
    ) as Map<String, dynamic>;
    return _MapData(
      bytes.buffer.asUint8List(bytes.offsetInBytes, bytes.lengthInBytes),
      labels.map((key, raw) {
        final pair = raw as List<dynamic>;
        return MapEntry(
          key,
          Offset((pair[1] as num).toDouble(), -(pair[0] as num).toDouble()),
        );
      }),
    );
  }

  bool isLand(int col, int row) {
    final index = row * columns + col % columns;
    return (land[index ~/ 8] & (1 << (index % 8))) != 0;
  }
}

class _Dots extends CustomPainter {
  const _Dots({
    required this.map,
    required this.camera,
    required this.dots,
    required this.pixelRatio,
  });

  final _MapData? map;
  final _Camera camera;
  final Color dots;
  final double pixelRatio;

  @override
  void paint(Canvas canvas, Size size) {
    final data = map;
    if (data == null || size.isEmpty) return;
    final center = camera.anchor(size);
    final scale = camera.scale(size);
    final origin = center - camera.center * scale;
    // A whole-pixel interval keeps antialiasing identical between dots.
    final pitch = math.max(1, (3.1 * pixelRatio).round()) / pixelRatio;
    final points = <double>[];
    for (double y = pitch / 2; y < size.height; y += pitch) {
      final row = (((y - origin.dy) / scale + 85) / _MapData.step).floor();
      if (row < 0 || row >= _MapData.rows) continue;
      for (double x = pitch / 2; x < size.width; x += pitch) {
        final col = (((x - origin.dx) / scale + 180) / _MapData.step).floor();
        if (data.isLand(col, row)) {
          points
            ..add(x)
            ..add(y);
        }
      }
    }

    canvas.save();
    canvas.clipRect(Offset.zero & size);
    canvas.drawRawPoints(
      ui.PointMode.points,
      Float32List.fromList(points),
      Paint()
        ..strokeCap = StrokeCap.round
        ..strokeWidth = 1.85
        ..color = dots.withValues(alpha: 0.26),
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(_Dots old) =>
      old.map != map ||
      old.camera != camera ||
      old.dots != dots ||
      old.pixelRatio != pixelRatio;
}

class _Marker extends CustomPainter {
  const _Marker({
    required this.camera,
    required this.pin,
    required this.pulse,
    required this.color,
  });

  final _Camera camera;
  final Offset pin;
  final double? pulse;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final point =
        camera.anchor(size) + (pin - camera.center) * camera.scale(size);
    canvas.save();
    canvas.clipRect(Offset.zero & size);
    if (pulse case final value?) {
      for (var index = 0; index < 3; index++) {
        final phase = (value + index / 3) % 1;
        final radius = 8 + phase * 54;
        final strength = (1 - phase) * 0.34;
        canvas.drawCircle(
          point,
          radius,
          Paint()
            ..shader = RadialGradient(
              colors: [
                color.withValues(alpha: 0),
                color.withValues(alpha: strength * 0.28),
                color.withValues(alpha: strength),
              ],
              stops: const [0, 0.65, 1],
            ).createShader(Rect.fromCircle(center: point, radius: radius)),
        );
      }
    }
    canvas.drawCircle(point, 7, Paint()..color = color);
    canvas.restore();
  }

  @override
  bool shouldRepaint(_Marker old) =>
      old.camera != camera ||
      old.pin != pin ||
      old.pulse != pulse ||
      old.color != color;
}
