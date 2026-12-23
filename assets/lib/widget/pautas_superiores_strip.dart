import 'dart:async';
import 'package:flutter/material.dart';
import 'package:cloud_firestore/cloud_firestore.dart';

class PautasSuperioresStrip extends StatefulWidget {
  final VoidCallback onTapPauteAqui;
  final VoidCallback onTapAliados;

  const PautasSuperioresStrip({
    super.key,
    required this.onTapPauteAqui,
    required this.onTapAliados,
  });

  @override
  State<PautasSuperioresStrip> createState() => _PautasSuperioresStripState();
}

class _PautasSuperioresStripState extends State<PautasSuperioresStrip> {
  final ScrollController _scrollController = ScrollController();
  Timer? _timer;
  StreamSubscription? _adsSub;
  List _liveSponsors = [];

  final List _defaultSponsors = [
    {
      'nombre': 'Aliado Disponible',
      'subtitulo': 'Espacio Premium',
      'icon': Icons.local_gas_station,
      'color': const Color(0xFFD32F2F),
      'imageUrl': '',
      'esPremium': true,
      'isPlaceholder': true,
    },
    {
      'nombre': 'Servicio Automotriz',
      'subtitulo': 'Espacio Premium',
      'icon': Icons.build_circle,
      'color': const Color(0xFF1565C0),
      'imageUrl': '',
      'esPremium': true,
      'isPlaceholder': true,
    },
    {
      'nombre': 'Llantas y Rines',
      'subtitulo': 'Espacio Estándar',
      'icon': Icons.tire_repair,
      'color': const Color(0xFFE65100),
      'imageUrl': '',
      'esPremium': false,
      'isPlaceholder': true,
    },
    {
      'nombre': 'Grúas y Seguros',
      'subtitulo': 'Espacio Estándar',
      'icon': Icons.car_repair,
      'color': const Color(0xFF1B5E20),
      'imageUrl': '',
      'esPremium': false,
      'isPlaceholder': true,
    },
  ];

  @override
  void initState() {
    super.initState();
    _escucharPautas();
    _timer = Timer.periodic(const Duration(seconds: 3), (_) {
      if (!mounted || !_scrollController.hasClients) return;
      final maxScroll = _scrollController.position.maxScrollExtent;
      if (maxScroll <= 0) return;

      final double siguiente = _scrollController.offset + 135;
      if (siguiente >= maxScroll + 40) {
        _scrollController.animateTo(
          0,
          duration: const Duration(milliseconds: 500),
          curve: Curves.easeOut,
        );
      } else {
        _scrollController.animateTo(
          siguiente.clamp(0.0, maxScroll),
          duration: const Duration(milliseconds: 450),
          curve: Curves.easeInOut,
        );
      }
    });
  }

  void _escucharPautas() {
    try {
      _adsSub = FirebaseFirestore.instance
          .collection('pautas_activas')
          .where('activo', isEqualTo: true)
          .where('pagoVerificado', isEqualTo: true)
          .snapshots()
          .listen((snapshot) {
        final List premiumSponsors = [];
        final List standardSponsors = [];

        for (final doc in snapshot.docs) {
          final raw = doc.data();
          final nombre = raw['negocio']?.toString() ?? 'Aliado S.O.S. Auto';
          final servicio = raw['servicio']?.toString() ?? 'Asistencia 24/7';
          final logoUrl =
              (raw['logoUrl'] ?? raw['imagenUrl'] ?? '').toString().trim();

          final planStr =
              (raw['plan'] ?? raw['tipoPlan'] ?? raw['categoriaPlan'] ?? '')
                  .toString()
                  .toLowerCase();
          final bool esPremium = raw['esPremium'] == true ||
              raw['premium'] == true ||
              planStr.contains('premium');

          final Map item = {
            'nombre': nombre,
            'subtitulo': servicio,
            'icon': esPremium ? Icons.workspace_premium : Icons.storefront,
            'color': esPremium
                ? const Color(0xFF0A192F)
                : const Color(0xFF1B5E20),
            'imageUrl': esPremium ? logoUrl : '',
            'esPremium': esPremium,
            'isPlaceholder': false,
          };

          if (esPremium) {
            premiumSponsors.add(item);
          } else {
            standardSponsors.add(item);
          }
        }

        if (mounted) {
          setState(() {
            _liveSponsors = [...premiumSponsors, ...standardSponsors];
          });
        }
      }, onError: (_) {});
    } catch (_) {}
  }

  @override
  void dispose() {
    _timer?.cancel();
    _adsSub?.cancel();
    _scrollController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final List sponsors =
        _liveSponsors.isNotEmpty ? _liveSponsors : _defaultSponsors;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(left: 2, bottom: 4),
          child: Row(
            children: [
              const Icon(
                Icons.workspace_premium,
                color: Color(0xFFD97706),
                size: 16,
              ),
              const SizedBox(width: 4),
              const Expanded(
                child: Text(
                  'Aliados Comerciales • Pautas',
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w800,
                    color: Color(0xFF0A192F),
                  ),
                ),
              ),
              GestureDetector(
                onTap: widget.onTapPauteAqui,
                child: const Text(
                  'Paute aquí →',
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w800,
                    color: Color(0xFF1B5E20),
                  ),
                ),
              ),
            ],
          ),
        ),
        SizedBox(
          height: 62,
          child: ListView.separated(
            controller: _scrollController,
            scrollDirection: Axis.horizontal,
            itemCount: sponsors.length,
            separatorBuilder: (_, __) => const SizedBox(width: 8),
            itemBuilder: (context, index) {
              final item = sponsors[index] as Map;
              final bool isPlaceholder = item['isPlaceholder'] == true;
              final bool esPremium = item['esPremium'] == true;
              final String imageUrl = (item['imageUrl'] ?? '').toString();
              final String subtitulo = (item['subtitulo'] ?? '').toString();
              final Color mainColor =
                  (item['color'] as Color?) ?? const Color(0xFF0A192F);

              return InkWell(
                onTap: isPlaceholder
                    ? widget.onTapPauteAqui
                    : widget.onTapAliados,
                borderRadius: BorderRadius.circular(10),
                child: Container(
                  width: esPremium ? 112 : 124,
                  padding:
                      const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
                  decoration: BoxDecoration(
                    color: esPremium ? const Color(0xFFFFFBEB) : Colors.white,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(
                      color: esPremium
                          ? const Color(0xFFF59E0B)
                          : const Color(0xFFCBD5E1),
                      width: esPremium ? 1.5 : 1.0,
                    ),
                    boxShadow: const [
                      BoxShadow(
                        color: Colors.black12,
                        blurRadius: 3,
                        offset: Offset(0, 1),
                      ),
                    ],
                  ),
                  child: esPremium
                      ? Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            if (imageUrl.isNotEmpty)
                              Expanded(
                                child: Image.network(
                                  imageUrl,
                                  fit: BoxFit.contain,
                                  errorBuilder: (_, __, ___) => Icon(
                                    item['icon'] as IconData,
                                    color: mainColor,
                                    size: 24,
                                  ),
                                ),
                              )
                            else
                              Container(
                                width: 28,
                                height: 28,
                                decoration: BoxDecoration(
                                  color: mainColor.withOpacity(0.12),
                                  shape: BoxShape.circle,
                                ),
                                child: Icon(
                                  item['icon'] as IconData,
                                  color: mainColor,
                                  size: 18,
                                ),
                              ),
                            const SizedBox(height: 3),
                            Text(
                              (item['nombre'] ?? 'Aliado').toString(),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              textAlign: TextAlign.center,
                              style: const TextStyle(
                                fontSize: 10.5,
                                fontWeight: FontWeight.w800,
                                color: Color(0xFF0A192F),
                              ),
                            ),
                          ],
                        )
                      : Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              (item['nombre'] ?? 'Aliado').toString(),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w800,
                                color: Color(0xFF1E293B),
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              subtitulo.isNotEmpty
                                  ? subtitulo
                                  : 'Aliado S.O.S. Auto',
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 9.5,
                                height: 1.1,
                                color: Color(0xFF475569),
                              ),
                            ),
                          ],
                        ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}
