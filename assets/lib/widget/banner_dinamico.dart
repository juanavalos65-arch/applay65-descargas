import 'dart:async';
import 'package:flutter/material.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import '../services/emergency_sound_service.dart';

typedef MapaDoc = Map<String, dynamic>;
typedef DocSnap = QueryDocumentSnapshot<MapaDoc>;
typedef QuerySnap = QuerySnapshot<MapaDoc>;
typedef SubSnap = StreamSubscription<QuerySnap>;

class BannerItemData {
  final String id;
  final String texto;
  final Color color;
  final IconData icono;
  final String tipo;
  final DateTime? expiraEn;

  const BannerItemData({
    required this.id,
    required this.texto,
    required this.color,
    required this.icono,
    required this.tipo,
    this.expiraEn,
  });
}

class BannerDinamico extends StatefulWidget {
  const BannerDinamico({super.key});

  static const int duracionAlertaMinutos = 20;

  static final ValueNotifier<List<BannerItemData>> _localItems =
      ValueNotifier<List<BannerItemData>>([]);

  static String _formatearConPlacaAlFrente(String texto) {
    final limpio = texto.trim();
    final match = RegExp(
      r'placa[:\s]*([A-Z0-9]{4,10})',
      caseSensitive: false,
    ).firstMatch(limpio);
    if (match != null) {
      final placa = match.group(1)!.toUpperCase();
      final sinPlacaAlFinal = limpio
          .replaceAll(
            RegExp(
              r'[\s\-•|]*placa[:\s]*[A-Z0-9]{4,10}',
              caseSensitive: false,
            ),
            '',
          )
          .trim();
      if (!sinPlacaAlFinal.startsWith('PLACA $placa')) {
        return 'PLACA $placa • $sinPlacaAlFinal';
      }
    }
    return limpio;
  }

  /// Reemplaza inmediatamente cualquier alerta local anterior por la nueva
  static Future<void> publicarLocal({
    required String id,
    required String texto,
    Color color = const Color(0xFFB71C1C),
    IconData icono = Icons.warning_amber_rounded,
    String tipo = 'alerta',
  }) async {
    final nueva = BannerItemData(
      id: id,
      texto: _formatearConPlacaAlFrente(texto),
      color: color,
      icono: icono,
      tipo: tipo,
      expiraEn: tipo == 'robo'
          ? null
          : DateTime.now()
              .toUtc()
              .add(const Duration(minutes: duracionAlertaMinutos)),
    );
    _localItems.value = [nueva];
  }

  static Future<void> quitarLocal(String id) async {
    final actual = List<BannerItemData>.from(_localItems.value);
    actual.removeWhere((item) => item.id == id);
    _localItems.value = actual;
  }

  @override
  State<BannerDinamico> createState() => _BannerDinamicoState();
}

class _BannerDinamicoState extends State<BannerDinamico> {
  final PageController _pageCtrl = PageController();
  final Set<String> _alertasYaNotificadas = {};
  final Map<String, String> _cacheVehiculos = {};

  Timer? _autoScrollTimer;
  int _currentIndex = 0;

  bool _cargaInicialRobos = true;
  bool _cargaInicialNovedades = true;
  bool _cargaInicialSOS = true;
  bool _cargaInicialAccidentes = true;

  BannerItemData? _alertaActivaNube;
  List<BannerItemData> _camarasNube = [];

  SubSnap? _subRobos;
  SubSnap? _subNovedades;
  SubSnap? _subSOS;
  SubSnap? _subAccidentes;
  SubSnap? _subCamaras;

  static const List<BannerItemData> _estadoBaseSinAlertas = [
    BannerItemData(
      id: 'estado_vial_ok',
      texto:
          '🛡️ S.O.S. AUTO • Tu copiloto de seguridad en todo el continente americano.',
      color: Color(0xFF1B5E20),
      icono: Icons.verified_user_rounded,
      tipo: 'novedad',
    ),
  ];

  @override
  void initState() {
    super.initState();
    BannerDinamico._localItems.addListener(_onLocalChanged);
    _escucharColeccionesNube();
    _iniciarRotacionAutomatica();
  }

  String _extraerPlaca(MapaDoc d) {
    final raw = (d['placa'] ?? d['plate'] ?? '').toString().trim().toUpperCase();
    if (raw == 'SIN PLACA' || raw == 'SINPLACA') return '';
    return raw;
  }

  String _armarEspecificacionVehiculo(MapaDoc d) {
    final directo =
        (d['detalleVehiculo'] ?? d['vehicleSpec'] ?? d['vehiculo'] ?? '')
            .toString()
            .trim();
    if (directo.isNotEmpty &&
        directo != 'Vehículo S.O.S. Auto' &&
        directo != 'Vehículo') {
      return directo;
    }

    final tipo =
        (d['vehicleType'] ?? d['tipoVehiculo'] ?? d['type'] ?? d['tipo'] ?? '')
            .toString()
            .trim();
    final marca = (d['brand'] ?? d['marca'] ?? '').toString().trim();
    final modelo =
        (d['model'] ?? d['modelo'] ?? d['linea'] ?? '').toString().trim();
    final color = (d['color'] ?? '').toString().trim();

    final partes = [
      if (tipo.isNotEmpty) tipo,
      if (marca.isNotEmpty) marca,
      if (modelo.isNotEmpty) modelo,
      if (color.isNotEmpty) 'color $color',
    ];
    return partes.join(' ').trim();
  }

  String _extraerDetalleVehiculo(MapaDoc d) {
    final local = _armarEspecificacionVehiculo(d);
    if (local.isNotEmpty) return local;

    final placa = _extraerPlaca(d);
    if (placa.isNotEmpty) {
      if (_cacheVehiculos.containsKey(placa)) {
        return _cacheVehiculos[placa] ?? '';
      }
      unawaited(_buscarVehiculoEnNube(placa));
    }
    return '';
  }

  Future<void> _buscarVehiculoEnNube(String placa) async {
    if (_cacheVehiculos.containsKey(placa)) return;
    _cacheVehiculos[placa] = '';
    try {
      var snap = await FirebaseFirestore.instance
          .collection('vehiculos')
          .where('placa', isEqualTo: placa)
          .limit(1)
          .get();
      if (snap.docs.isEmpty) {
        snap = await FirebaseFirestore.instance
            .collection('vehicles')
            .where('placa', isEqualTo: placa)
            .limit(1)
            .get();
      }
      if (snap.docs.isNotEmpty) {
        final specs = _armarEspecificacionVehiculo(snap.docs.first.data());
        if (specs.isNotEmpty && mounted) {
          setState(() {
            _cacheVehiculos[placa] = specs;
          });
        }
      }
    } catch (_) {}
  }

  Future<String> _obtenerVehiculoParaVoz(MapaDoc d, String placa) async {
    final actual = _extraerDetalleVehiculo(d);
    if (actual.isNotEmpty) return actual;
    if (placa.isEmpty) return '';
    await _buscarVehiculoEnNube(placa);
    return _cacheVehiculos[placa] ?? '';
  }

  String _deletrearPlacaParaVoz(String placa) {
    final limpia = placa.trim().toUpperCase();
    if (limpia.isEmpty || limpia == 'SIN PLACA' || limpia == 'SINPLACA') {
      return '';
    }
    return limpia.split('').join(' ');
  }

  DateTime? _parseFecha(dynamic val) {
    if (val == null) return null;
    if (val is Timestamp) return val.toDate().toUtc();
    if (val is DateTime) return val.toUtc();
    if (val is int) {
      return DateTime.fromMillisecondsSinceEpoch(val, isUtc: true);
    }
    if (val is Map && val['_seconds'] != null) {
      final secs = int.tryParse(val['_seconds'].toString());
      if (secs != null) {
        return DateTime.fromMillisecondsSinceEpoch(secs * 1000, isUtc: true);
      }
    }
    return DateTime.tryParse(val.toString())?.toUtc();
  }

  DateTime? _obtenerFechaDocumento(MapaDoc d) {
    return _parseFecha(d['timestamp']) ??
        _parseFecha(d['createdAt']) ??
        _parseFecha(d['creadoEn']) ??
        _parseFecha(d['fecha']) ??
        _parseFecha(d['hora']);
  }

  bool _estaVigente(MapaDoc d, DateTime ahoraUtc, {bool recienLlegado = false}) {
    final fechaDoc = _obtenerFechaDocumento(d);
    if (fechaDoc == null) return recienLlegado;
    final diferenciaMin = ahoraUtc.difference(fechaDoc).inMinutes;
    return diferenciaMin <= BannerDinamico.duracionAlertaMinutos &&
        diferenciaMin >= -15;
  }

  void _saltarAlInicio() {
    _currentIndex = 0;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _pageCtrl.hasClients) {
        _pageCtrl.jumpToPage(0);
      }
    });
  }

  void _reemplazarAlertaBanner(BannerItemData nuevaAlerta) {
    if (!mounted) return;
    // Bug 3 corregido: limpia alertas locales para que la de nube tenga prioridad
    BannerDinamico._localItems.value = [];
    setState(() {
      _alertaActivaNube = nuevaAlerta;
      _saltarAlInicio();
    });
  }

  void _onLocalChanged() {
    if (!mounted) return;
    setState(() {
      if (BannerDinamico._localItems.value.isNotEmpty) {
        _saltarAlInicio();
      }
    });
  }

  void _escucharColeccionesNube() {
    // 1. Vehículos robados (sin expiración por tiempo mientras esté activo)
    try {
      _subRobos = FirebaseFirestore.instance
          .collection('vehiculos_robados')
          .limit(30)
          .snapshots()
          .listen((snap) async {
        if (!mounted) return;

        // Bug 1 corregido: no hacer return en la carga inicial
        final esCargaInicial = _cargaInicialRobos;
        if (_cargaInicialRobos) {
          _cargaInicialRobos = false;
        }

        for (final change in snap.docChanges) {
          if (change.type == DocumentChangeType.added) {
            final d = change.doc.data() ?? {};
            if (d['estado'] == 'recuperado' || d['activo'] == false) continue;

            final clave = 'robo-${change.doc.id}';
            if (_alertasYaNotificadas.contains(clave)) continue;
            _alertasYaNotificadas.add(clave);

            final placa = _extraerPlaca(d);
            final placaTexto = placa.isNotEmpty ? 'PLACA $placa' : 'SIN PLACA';
            final vehiculo = await _obtenerVehiculoParaVoz(d, placa);
            final ciudad = (d['ciudad'] ?? d['city'] ?? 'Colombia').toString();
            final detalle =
                (d['detalle'] ?? d['ultimaUbicacion'] ?? '').toString();
            final placaVoz = _deletrearPlacaParaVoz(placa);

            final textoBanner =
                '🚨 ROBO $placaTexto • ${vehiculo.isNotEmpty ? vehiculo : "Vehículo"} ($ciudad)${detalle.isNotEmpty ? " - $detalle" : ""}';

            _reemplazarAlertaBanner(
              BannerItemData(
                id: clave,
                texto: textoBanner,
                color: const Color(0xFFB71C1C),
                icono: Icons.warning_amber_rounded,
                tipo: 'robo',
              ),
            );

            if (!esCargaInicial) {
              final textoVoz =
                  'Alerta de robo de auto en S.O.S. Auto. '
                  '${placaVoz.isNotEmpty ? "Placa $placaVoz. " : ""}'
                  '${vehiculo.isNotEmpty ? "$vehiculo. " : "Vehículo reportado. "}'
                  '${ciudad.isNotEmpty ? "En $ciudad." : ""}';

              unawaited(
                EmergencySoundService.startSiren(
                  mensaje: textoVoz,
                  repeticiones: 2,
                ),
              );
            }
          }
        }
      }, onError: (e) {
        debugPrint('Error leyendo vehiculos_robados: $e');
      });
    } catch (_) {}

    // 2. Accidentes viales
    try {
      _subAccidentes = FirebaseFirestore.instance
          .collection('accidentes')
          .limit(30)
          .snapshots()
          .listen((snap) async {
        if (!mounted) return;
        final ahora = DateTime.now().toUtc();

        // Bug 1 corregido: no hacer return en la carga inicial
        final esCargaInicial = _cargaInicialAccidentes;
        if (_cargaInicialAccidentes) {
          _cargaInicialAccidentes = false;
        }

        for (final change in snap.docChanges) {
          if (change.type == DocumentChangeType.added) {
            final d = change.doc.data() ?? {};
            if (d['activo'] == false || d['active'] == false) continue;
            // Bug 2 corregido: agregado ! antes de _estaVigente
            if (!_estaVigente(d, ahora, recienLlegado: !esCargaInicial)) continue;

            final clave = 'acc-${change.doc.id}';
            if (_alertasYaNotificadas.contains(clave)) continue;
            _alertasYaNotificadas.add(clave);

            final placa = _extraerPlaca(d);
            final vehiculo = await _obtenerVehiculoParaVoz(d, placa);
            final gravedad = (d['gravedad'] ?? 'Accidente vial').toString();
            final ciudad = (d['ciudad'] ?? d['sector'] ?? '').toString();
            final placaVoz = _deletrearPlacaParaVoz(placa);
            final prefijoPlaca = placa.isNotEmpty ? 'PLACA $placa • ' : '';
            final prefijoVehiculo = vehiculo.isNotEmpty ? '$vehiculo • ' : '';

            _reemplazarAlertaBanner(
              BannerItemData(
                id: clave,
                texto:
                    '🚑 ACCIDENTE: $prefijoPlaca$prefijoVehiculo$gravedad${ciudad.isNotEmpty ? " ($ciudad)" : ""}',
                color: const Color(0xFFE65100),
                icono: Icons.car_crash,
                tipo: 'accidente',
                expiraEn: DateTime.now().toUtc().add(
                      const Duration(
                          minutes: BannerDinamico.duracionAlertaMinutos),
                    ),
              ),
            );

            if (!esCargaInicial) {
              final textoVoz =
                  'Alerta de accidente vial. $gravedad. '
                  '${placaVoz.isNotEmpty ? "Placa $placaVoz. " : ""}'
                  '${vehiculo.isNotEmpty ? "$vehiculo. " : ""}'
                  '${ciudad.isNotEmpty ? "En $ciudad. " : ""}Conduzca con precaución.';

              unawaited(
                EmergencySoundService.startSiren(
                  mensaje: textoVoz,
                  repeticiones: 2,
                ),
              );
            }
          }
        }
      }, onError: (e) {
        debugPrint('Error leyendo accidentes: $e');
      });
    } catch (_) {}

    // 3. Novedades viales
    try {
      _subNovedades = FirebaseFirestore.instance
          .collection('novedades_viales')
          .limit(30)
          .snapshots()
          .listen((snap) async {
        if (!mounted) return;
        final ahora = DateTime.now().toUtc();

        // Bug 1 corregido: no hacer return en la carga inicial
        final esCargaInicial = _cargaInicialNovedades;
        if (_cargaInicialNovedades) {
          _cargaInicialNovedades = false;
        }

        for (final change in snap.docChanges) {
          if (change.type == DocumentChangeType.added) {
            final d = change.doc.data() ?? {};
            if (d['activo'] == false || d['active'] == false) continue;

            final bool esPermanente = d['esPermanente'] == true;
            // Bug 2 corregido: agregado ! antes de _estaVigente
            if (!esPermanente &&
                !_estaVigente(d, ahora, recienLlegado: !esCargaInicial)) {
              continue;
            }

            final clave = 'nov-${change.doc.id}';
            if (_alertasYaNotificadas.contains(clave)) continue;
            _alertasYaNotificadas.add(clave);

            final tipo =
                (d['tipo'] ?? d['titulo'] ?? 'Novedad vial').toString();
            final categoria = (d['categoria'] ?? '').toString();
            final placa = _extraerPlaca(d);
            final vehiculo = await _obtenerVehiculoParaVoz(d, placa);
            final ciudad = (d['ciudad'] ?? d['sector'] ?? '').toString();
            final placaVoz = _deletrearPlacaParaVoz(placa);
            final bool esSOS =
                categoria.contains('Emergencia') || tipo.contains('Peligro');
            final bool esAccidente =
                categoria.contains('Accidente') || tipo.contains('Accidente');

            final prefijoPlaca = placa.isNotEmpty ? 'PLACA $placa • ' : '';
            final prefijoVehiculo = vehiculo.isNotEmpty ? '$vehiculo • ' : '';
            final expira = esPermanente
                ? null
                : DateTime.now().toUtc().add(
                      const Duration(
                          minutes: BannerDinamico.duracionAlertaMinutos),
                    );

            if (esSOS) {
              _reemplazarAlertaBanner(
                BannerItemData(
                  id: clave,
                  texto:
                      '🆘 EN PELIGRO: $prefijoPlaca$prefijoVehiculo$tipo${ciudad.isNotEmpty ? " ($ciudad)" : ""}',
                  color: const Color(0xFFD50000),
                  icono: Icons.notifications_active,
                  tipo: 'emergencia',
                  expiraEn: expira,
                ),
              );

              if (!esCargaInicial) {
                final textoVoz =
                    'Alerta de emergencia S.O.S. Persona en peligro. '
                    '${placaVoz.isNotEmpty ? "Placa $placaVoz. " : ""}'
                    '${vehiculo.isNotEmpty ? "$vehiculo. " : ""}'
                    '${ciudad.isNotEmpty ? "En $ciudad." : ""}';

                unawaited(
                  EmergencySoundService.startSiren(
                    mensaje: textoVoz,
                    repeticiones: 2,
                  ),
                );
              }
            } else if (esAccidente) {
              _reemplazarAlertaBanner(
                BannerItemData(
                  id: clave,
                  texto:
                      '🚑 ACCIDENTE: $prefijoPlaca$prefijoVehiculo$tipo${ciudad.isNotEmpty ? " ($ciudad)" : ""}',
                  color: const Color(0xFFE65100),
                  icono: Icons.car_crash,
                  tipo: 'accidente',
                  expiraEn: expira,
                ),
              );

              if (!esCargaInicial) {
                final textoVoz =
                    'Alerta de accidente vial. $tipo. '
                    '${placaVoz.isNotEmpty ? "Placa $placaVoz. " : ""}'
                    '${vehiculo.isNotEmpty ? "$vehiculo. " : ""}'
                    '${ciudad.isNotEmpty ? "En $ciudad. " : ""}Conduzca con precaución.';

                unawaited(
                  EmergencySoundService.startSiren(
                    mensaje: textoVoz,
                    repeticiones: 2,
                  ),
                );
              }
            } else {
              _reemplazarAlertaBanner(
                BannerItemData(
                  id: clave,
                  texto: ciudad.isNotEmpty ? '⚠️ $tipo - $ciudad' : '⚠️ $tipo',
                  color: const Color(0xFFE65100),
                  icono: Icons.traffic_rounded,
                  tipo: 'novedad',
                  expiraEn: expira,
                ),
              );

              if (!esCargaInicial) {
                final textoVoz =
                    'Atención conductor. $tipo'
                    '${ciudad.isNotEmpty ? " en $ciudad" : ""}.';

                unawaited(
                  EmergencySoundService.anunciarNovedadVial(
                    textoVoz,
                    enfriamientoSegundos: 3,
                  ),
                );
              }
            }
          }
        }
      }, onError: (e) {
        debugPrint('Error leyendo novedades_viales: $e');
      });
    } catch (_) {}

    // 4. Emergencias SOS
    try {
      _subSOS = FirebaseFirestore.instance
          .collection('emergencias_sos')
          .limit(30)
          .snapshots()
          .listen((snap) async {
        if (!mounted) return;
        final ahora = DateTime.now().toUtc();

        // Bug 1 corregido: no hacer return en la carga inicial
        final esCargaInicial = _cargaInicialSOS;
        if (_cargaInicialSOS) {
          _cargaInicialSOS = false;
        }

        for (final change in snap.docChanges) {
          if (change.type == DocumentChangeType.added) {
            final d = change.doc.data() ?? {};
            if (d['estado'] == 'resuelto' || d['activo'] == false) continue;
            if (!_estaVigente(d, ahora, recienLlegado: !esCargaInicial)) continue;

            final clave = 'sos-${change.doc.id}';
            if (_alertasYaNotificadas.contains(clave)) continue;
            _alertasYaNotificadas.add(clave);

            final mensaje =
                (d['mensaje'] ?? d['tipo'] ?? 'Persona en peligro').toString();
            final placa = _extraerPlaca(d);
            final vehiculo = await _obtenerVehiculoParaVoz(d, placa);
            final ciudad = (d['ciudad'] ?? d['sector'] ?? '').toString();
            final placaVoz = _deletrearPlacaParaVoz(placa);
            final prefijoPlaca = placa.isNotEmpty ? 'PLACA $placa • ' : '';
            final prefijoVehiculo = vehiculo.isNotEmpty ? '$vehiculo • ' : '';

            _reemplazarAlertaBanner(
              BannerItemData(
                id: clave,
                texto:
                    '🆘 EN PELIGRO: $prefijoPlaca$prefijoVehiculo$mensaje${ciudad.isNotEmpty ? " ($ciudad)" : ""}',
                color: const Color(0xFFD50000),
                icono: Icons.notifications_active,
                tipo: 'emergencia',
                expiraEn: DateTime.now().toUtc().add(
                      const Duration(
                          minutes: BannerDinamico.duracionAlertaMinutos),
                    ),
              ),
            );

            if (!esCargaInicial) {
              final textoVoz =
                  'Alerta de emergencia S.O.S. Atención. '
                  '${placaVoz.isNotEmpty ? "Placa $placaVoz. " : ""}'
                  '${vehiculo.isNotEmpty ? "$vehiculo. " : ""}'
                  '${ciudad.isNotEmpty ? "En $ciudad." : ""}';

              unawaited(
                EmergencySoundService.startSiren(
                  mensaje: textoVoz,
                  repeticiones: 2,
                ),
              );
            }
          }
        }
      }, onError: (e) {
        debugPrint('Error leyendo emergencias_sos: $e');
      });
    } catch (_) {}

    // 5. Cámaras de fotodetección permanentes
    try {
      _subCamaras = FirebaseFirestore.instance
          .collection('camaras_fotodeteccion')
          .limit(30)
          .snapshots()
          .listen((snap) {
        if (!mounted) return;
        setState(() {
          _camarasNube = snap.docs
              .where((doc) => doc.data()['activo'] != false)
              .map((doc) {
            final d = doc.data();
            final desc = (d['descripcion'] ??
                    d['sector'] ??
                    'Cámara de fotodetección')
                .toString();
            return BannerItemData(
              id: 'cam_${doc.id}',
              texto: '📸 RADAR / FOTODETECCIÓN • $desc',
              color: const Color(0xFF004D40),
              icono: Icons.speed,
              tipo: 'novedad',
            );
          }).toList();
        });
      }, onError: (e) {
        debugPrint('Error leyendo camaras_fotodeteccion: $e');
      });
    } catch (_) {}
  }

  List<BannerItemData> _construirListaAlertas(List<BannerItemData> locales) {
    final ahoraUtc = DateTime.now().toUtc();

    for (final item in locales) {
      if (item.expiraEn == null || ahoraUtc.isBefore(item.expiraEn!.toUtc())) {
        return [item];
      }
    }

    final nube = _alertaActivaNube;
    if (nube != null) {
      if (nube.expiraEn == null || ahoraUtc.isBefore(nube.expiraEn!.toUtc())) {
        return [nube];
      }
    }

    if (_camarasNube.isNotEmpty) return _camarasNube;
    return _estadoBaseSinAlertas;
  }

  void _iniciarRotacionAutomatica() {
    _autoScrollTimer?.cancel();
    _autoScrollTimer = Timer.periodic(const Duration(seconds: 4), (_) {
      if (!mounted) return;

      final ahoraUtc = DateTime.now().toUtc();

      final localesActuales = BannerDinamico._localItems.value;
      final localesActivas = localesActuales
          .where((item) =>
              item.expiraEn == null || ahoraUtc.isBefore(item.expiraEn!.toUtc()))
          .toList();
      if (localesActivas.length != localesActuales.length) {
        BannerDinamico._localItems.value = localesActivas;
      }

      if (_alertaActivaNube != null &&
          _alertaActivaNube!.expiraEn != null &&
          !ahoraUtc.isBefore(_alertaActivaNube!.expiraEn!.toUtc())) {
        setState(() {
          _alertaActivaNube = null;
        });
      }

      if (!_pageCtrl.hasClients) return;
      final items = _construirListaAlertas(BannerDinamico._localItems.value);
      final int total = items.length;
      if (total <= 1) return;
      _currentIndex = (_currentIndex + 1).remainder(total).toInt();
      _pageCtrl.animateToPage(
        _currentIndex,
        duration: const Duration(milliseconds: 400),
        curve: Curves.easeInOut,
      );
    });
  }

  @override
  void dispose() {
    BannerDinamico._localItems.removeListener(_onLocalChanged);
    _autoScrollTimer?.cancel();
    _subRobos?.cancel();
    _subNovedades?.cancel();
    _subSOS?.cancel();
    _subAccidentes?.cancel();
    _subCamaras?.cancel();
    _pageCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<List<BannerItemData>>(
      valueListenable: BannerDinamico._localItems,
      builder: (context, locales, _) {
        final items = _construirListaAlertas(locales);
        return SizedBox(
          height: 58,
          width: double.infinity,
          child: PageView.builder(
            controller: _pageCtrl,
            itemCount: items.length,
            onPageChanged: (index) => _currentIndex = index,
            itemBuilder: (context, index) {
              final item = items[index % items.length];
              return Container(
                margin: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                padding:
                    const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                decoration: BoxDecoration(
                  color: item.color,
                  borderRadius: BorderRadius.circular(14),
                  boxShadow: const [
                    BoxShadow(
                      color: Colors.black26,
                      blurRadius: 4,
                      offset: Offset(0, 2),
                    ),
                  ],
                ),
                child: Row(
                  children: [
                    Icon(item.icono, color: Colors.white, size: 22),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        item.texto,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 12.5,
                          height: 1.15,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                  ],
                ),
              );
            },
          ),
        );
      },
    );
  }
}
