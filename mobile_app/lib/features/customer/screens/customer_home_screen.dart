import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import '../../../core/models/order_model.dart';
import '../../../core/models/branch_model.dart';
import '../../../core/services/cart_service.dart';
import '../../../core/services/dolar_api_service.dart';
import '../../../core/services/session_service.dart';
import '../../../core/services/api_service.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/age_restriction_helper.dart';
import '../widgets/branch_selector_bottom_sheet.dart';
import 'store_detail_screen.dart';
import 'checkout_sheet.dart';
import 'customer_tracking_screen.dart';
import 'user_profile_screen.dart';
import 'saved_addresses_screen.dart';
import '../../auth/screens/customer_login_screen.dart';

class CustomerHomeScreen extends StatefulWidget {
  final SessionService sessionService;

  const CustomerHomeScreen({super.key, required this.sessionService});

  @override
  State<CustomerHomeScreen> createState() => _CustomerHomeScreenState();
}

class _CustomerHomeScreenState extends State<CustomerHomeScreen> {
  int _selectedTab = 0;
  String _selectedCategory = 'Todos';
  bool _isLoadingStores = false;
  bool _isStoreGridView = false;
  List<BannerItem> _banners = [];
  final PageController _bannerController = PageController();
  int _currentBannerIndex = 0;
  Timer? _liveOrdersSyncTimer;
  Timer? _notifSyncTimer;
  int _unreadNotificationsCount = 0;
  final Set<String> _knownNotificationIds = {};
  bool _isFirstNotifSync = true;

  List<Map<String, dynamic>> _stores = [];
  List<Map<String, dynamic>> _supabaseCategories = [];
  final TextEditingController _searchController = TextEditingController();
  String _searchQuery = '';
  Timer? _searchDebounceTimer;

  void _onSearchChanged(String val) {
    _searchDebounceTimer?.cancel();
    _searchDebounceTimer = Timer(const Duration(milliseconds: 300), () {
      if (mounted) {
        setState(() {
          _searchQuery = val.trim().toLowerCase();
        });
      }
    });
  }

  void _onSessionChanged() {
    if (mounted) {
      setState(() {});
    }
  }

  @override
  void initState() {
    super.initState();
    widget.sessionService.addListener(_onSessionChanged);
    widget.sessionService.syncFavoritesWithCloud();
    _loadTenants();
    _loadCategories();
    _loadBanners();
    _startLiveOrdersSync();
    _startNotificationsSync();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _checkPendingCart();
    });
  }

  Future<void> _checkPendingCart() async {
    final cart = CartService();
    if (cart.items.isNotEmpty) return;

    final user = widget.sessionService.currentUser;
    final accountKey = user?.email ?? user?.phone ?? 'default';
    final savedCart = await cart.getPendingSavedCart(identifier: accountKey);
    if (savedCart == null || !mounted) return;

    final items = savedCart['items'] as List?;
    final storeName = savedCart['storeName']?.toString() ?? 'el comercio';
    final count = items?.length ?? 0;
    if (count == 0) return;

    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (ctx) {
        final isDark = Theme.of(ctx).brightness == Brightness.dark;
        return AlertDialog(
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
          backgroundColor: isDark ? const Color(0xFF1E293B) : Colors.white,
          title: Row(
            children: [
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: AppTheme.primary.withOpacity(0.15),
                  shape: BoxShape.circle,
                ),
                child: const Icon(Icons.shopping_bag_rounded,
                    color: AppTheme.primary, size: 22),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  '¡Carrito Pendiente!',
                  style: GoogleFonts.outfit(
                    fontSize: 17,
                    fontWeight: FontWeight.w800,
                    color: isDark ? Colors.white : const Color(0xFF0F172A),
                  ),
                ),
              ),
            ],
          ),
          content: Text(
            'Tienes $count producto(s) guardado(s) de tu sesión anterior en $storeName.\n\n¿Deseas continuar tu pedido donde lo dejaste o empezar un carrito nuevo?',
            style: GoogleFonts.outfit(
              fontSize: 13.5,
              height: 1.4,
              color: isDark ? Colors.white70 : const Color(0xFF475569),
            ),
          ),
          actionsPadding:
              const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          actions: [
            TextButton(
              onPressed: () async {
                Navigator.pop(ctx);
                await cart.discardSavedCart(identifier: accountKey);
              },
              child: Text(
                'Empezar de nuevo',
                style: GoogleFonts.outfit(
                  color: Colors.redAccent,
                  fontWeight: FontWeight.w700,
                  fontSize: 13,
                ),
              ),
            ),
            ElevatedButton(
              onPressed: () async {
                Navigator.pop(ctx);
                await cart.restoreSavedCart(identifier: accountKey);
                if (mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      content: Text(
                          '✓ Se recuperaron $count producto(s) en tu carrito'),
                      backgroundColor: const Color(0xFF10B981),
                      duration: const Duration(seconds: 3),
                      behavior: SnackBarBehavior.floating,
                    ),
                  );
                }
              },
              style: ElevatedButton.styleFrom(
                backgroundColor: AppTheme.primary,
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12)),
                padding:
                    const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
              ),
              child: Text(
                'Continuar pedido',
                style: GoogleFonts.outfit(
                  fontWeight: FontWeight.w800,
                  fontSize: 13,
                ),
              ),
            ),
          ],
        );
      },
    );
  }

  void _startNotificationsSync() {
    _notifSyncTimer?.cancel();
    _syncNotifications();
    _notifSyncTimer = Timer.periodic(
        const Duration(seconds: 10), (_) => _syncNotifications());
  }

  bool _isNotificationForCurrentUser(Map<String, dynamic> n) {
    final type = (n['type'] ?? '').toString().toLowerCase();
    if (type != 'order_status') return true;

    final data = n['data'] is Map ? Map<String, dynamic>.from(n['data'] as Map) : const <String, dynamic>{};
    final currentUser = widget.sessionService.currentUser;
    final currentUid = currentUser?.id.trim() ?? '';
    final notifUid = (data['customerUserId'] ?? '').toString().trim();
    if (currentUid.isNotEmpty && notifUid.isNotEmpty && notifUid == currentUid) {
      return true;
    }

    final notifOrderId = (data['orderId'] ?? '').toString().trim();
    final notifOrderNum = (data['orderNumber'] ?? '').toString().replaceAll('#', '').trim();
    for (final ord in CartService().orderHistory) {
      if (notifOrderId.isNotEmpty && ord.id == notifOrderId) return true;
      if (notifOrderNum.isNotEmpty && ord.orderNumber.replaceAll('#', '').trim() == notifOrderNum) {
        return true;
      }
    }

    final userPhoneDigits = (currentUser?.phone ?? '').replaceAll(RegExp(r'\D'), '');
    final notifPhoneDigits = (data['customerPhone'] ?? '').toString().replaceAll(RegExp(r'\D'), '');
    if (userPhoneDigits.length >= 7 && notifPhoneDigits.length >= 7) {
      final uTail = userPhoneDigits.length > 10 ? userPhoneDigits.substring(userPhoneDigits.length - 10) : userPhoneDigits;
      final nTail = notifPhoneDigits.length > 10 ? notifPhoneDigits.substring(notifPhoneDigits.length - 10) : notifPhoneDigits;
      if (uTail == nTail) return true;
    }

    return false;
  }

  Future<void> _syncNotifications() async {
    try {
      final rawNotifs = await ApiService().fetchNotifications();
      if (!mounted || rawNotifs.isEmpty) return;
      final notifs = rawNotifs.where(_isNotificationForCurrentUser).toList();
      if (notifs.isEmpty) {
        if (_isFirstNotifSync) {
          _isFirstNotifSync = false;
        }
        return;
      }

      int newCount = 0;
      Map<String, dynamic>? latestNewNotif;

      for (final n in notifs) {
        final id = n['id']?.toString() ?? '';
        if (id.isNotEmpty && !_knownNotificationIds.contains(id)) {
          _knownNotificationIds.add(id);
          if (!_isFirstNotifSync) {
            newCount++;
            latestNewNotif ??= n;
          }
        }
      }

      if (_isFirstNotifSync) {
        _isFirstNotifSync = false;
        if (mounted) {
          setState(() {
            _unreadNotificationsCount = notifs.length;
          });
        }
      } else if (newCount > 0 && latestNewNotif != null) {
        if (mounted) {
          setState(() {
            _unreadNotificationsCount += newCount;
          });
          HapticFeedback.mediumImpact();
          ScaffoldMessenger.of(context).hideCurrentSnackBar();
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              behavior: SnackBarBehavior.floating,
              backgroundColor: AppTheme.primary,
              margin: const EdgeInsets.only(top: 10, left: 16, right: 16),
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(16)),
              duration: const Duration(seconds: 4),
              content: Row(
                children: [
                  const Icon(Icons.notifications_active_rounded,
                      color: Colors.white, size: 24),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          latestNewNotif['title'] ?? 'Nueva Notificación',
                          style: GoogleFonts.outfit(
                              fontWeight: FontWeight.w800,
                              color: Colors.white,
                              fontSize: 13),
                        ),
                        Text(
                          latestNewNotif['body'] ??
                              latestNewNotif['message'] ??
                              '',
                          style: GoogleFonts.outfit(
                              color: Colors.white.withOpacity(0.9),
                              fontSize: 11),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          );
        }
      }
    } catch (_) {}
  }

  void _startLiveOrdersSync() {
    _liveOrdersSyncTimer?.cancel();
    _liveOrdersSyncTimer = Timer.periodic(const Duration(seconds: 20), (_) {
      if (!mounted) return;
      if (CartService().activeOrder == null) return;
      final user = widget.sessionService.currentUser;
      final phone = user?.phone.trim() ?? '';
      final name = user?.name.trim() ?? '';
      if (phone.length >= 7) {
        CartService().syncOrdersWithCloud(phone);
      } else if (name.length >= 4 &&
          name.toLowerCase() != 'cliente' &&
          name.toLowerCase() != 'invitado') {
        CartService().syncOrdersWithCloud(name);
      }
    });
  }

  @override
  void dispose() {
    widget.sessionService.removeListener(_onSessionChanged);
    _searchDebounceTimer?.cancel();
    _searchController.dispose();
    _bannerController.dispose();
    _liveOrdersSyncTimer?.cancel();
    _notifSyncTimer?.cancel();
    super.dispose();
  }

  void _onBannerTapped(BannerItem b) {
    if (b.couponCode != null && b.couponCode!.isNotEmpty) {
      Clipboard.setData(ClipboardData(text: b.couponCode!));
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
              '¡Cupón "${b.couponCode}" copiado al portapapeles! Úsalo al pagar 🎉'),
          backgroundColor: const Color(0xFF10B981),
          behavior: SnackBarBehavior.floating,
          duration: const Duration(seconds: 2),
        ),
      );
    }

    final link = (b.linkUrl ?? '').trim();
    if (link.isNotEmpty) {
      final slug =
          link.replaceAll('/t/', '').replaceAll('/', '').trim().toLowerCase();
      final matchedStore = _stores.firstWhere(
        (s) =>
            (s['slug']?.toString().toLowerCase() == slug) ||
            (s['id']?.toString() == slug) ||
            (s['name']?.toString().toLowerCase().contains(slug) == true),
        orElse: () => <String, dynamic>{},
      );
      if (matchedStore.isNotEmpty) {
        Navigator.push(
          context,
          MaterialPageRoute(
            builder: (_) => StoreDetailScreen(
              storeData: matchedStore,
              sessionService: widget.sessionService,
            ),
          ),
        );
        return;
      }
    }

    if (_stores.isNotEmpty && (b.couponCode == null || b.couponCode!.isEmpty)) {
      Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => StoreDetailScreen(
            storeData: _stores.first,
            sessionService: widget.sessionService,
          ),
        ),
      );
    }
  }

  Future<void> _loadBanners() async {
    final banners = await ApiService().fetchBanners();
    // Banners destacados en la app móvil: Solo para Plan Franquicia o promociones del sistema
    final filtered = banners.where((b) {
      if (b.tenantId == null || b.tenantId!.isEmpty) return true;
      return b.isFranquicia || b.planCode?.toUpperCase() == 'FRANQUICIA';
    }).toList();

    if (mounted) {
      setState(() {
        _banners = filtered.isNotEmpty ? filtered : banners;
      });
    }
  }

  Color _parseHexColor(dynamic hex,
      {Color fallback = const Color(0xFFF97316)}) {
    if (hex == null) return fallback;
    final str = hex.toString().trim();
    if (str.isEmpty) return fallback;
    try {
      final clean = str.replaceAll('#', '');
      if (clean.length == 6) {
        return Color(int.parse('0xFF$clean'));
      } else if (clean.length == 8) {
        return Color(int.parse('0x$clean'));
      }
    } catch (_) {}
    return fallback;
  }

  bool _isStoreOpenNow(Map<String, dynamic> store) {
    try {
      final rawBranches = store['branches'];
      if (rawBranches is List && rawBranches.isNotEmpty) {
        final branches = rawBranches
            .map((b) => b is Branch ? b : Branch.fromJson(b as Map<String, dynamic>))
            .where((b) => b.status == 'active')
            .toList();
        if (branches.isNotEmpty) {
          return branches.any((b) => b.isOpenRightNow);
        } else {
          return false;
        }
      }

      final rawBh = store['business_hours'] is Map
          ? store['business_hours'] as Map
          : null;
      if (rawBh?['forceOpen'] == true || rawBh?['force_open'] == true) {
        return true;
      }
      if (rawBh?['isOpenToday'] == false || store['is_open_now'] == false || store['isOpenNow'] == false) {
        return false;
      }

      // Timezone Venezuela UTC-4
      final nowUtc = DateTime.now().toUtc();
      final now = nowUtc.subtract(const Duration(hours: 4));
      final cur = now.hour * 60 + now.minute;

      final rawSDays = store['scheduleDays'] ?? rawBh?['scheduleDays'];

      if (rawSDays is List && rawSDays.isNotEmpty) {
        const dartWeekdays = [
          'lunes',
          'martes',
          'miercoles',
          'jueves',
          'viernes',
          'sabado',
          'domingo'
        ];
        final todayName = dartWeekdays[now.weekday - 1];

        final todayConfig = rawSDays.firstWhere((d) {
          if (d is! Map) return false;
          final dayStr = (d['day'] ?? '')
              .toString()
              .toLowerCase()
              .replaceAll('á', 'a')
              .replaceAll('é', 'e')
              .replaceAll('í', 'i')
              .replaceAll('ó', 'o')
              .replaceAll('ú', 'u');
          return dayStr == todayName;
        }, orElse: () => null);

        if (todayConfig is Map) {
          final isOpenDay = todayConfig['open'] == true;
          if (!isOpenDay) return false;

          final dOpen = (todayConfig['from'] ??
                  store['open_time'] ??
                  store['openTime'] ??
                  '11:00')
              .toString();
          final dClose = (todayConfig['to'] ??
                  store['close_time'] ??
                  store['closeTime'] ??
                  '23:00')
              .toString();
          final oParts = dOpen.split(':').map(int.parse).toList();
          final cParts = dClose.split(':').map(int.parse).toList();
          final o = (oParts.isNotEmpty ? oParts[0] : 11) * 60 +
              (oParts.length > 1 ? oParts[1] : 0);
          final c = (cParts.isNotEmpty ? cParts[0] : 23) * 60 +
              (cParts.length > 1 ? cParts[1] : 0);

          if (c > o) {
            return cur >= o && cur < c;
          } else {
            return cur >= o || cur < c;
          }
        }
      }

      final openStr =
          store['open_time'] ?? store['openTime'] ?? rawBh?['open'] ?? '11:00';
      final closeStr = store['close_time'] ??
          store['closeTime'] ??
          rawBh?['close'] ??
          '23:00';
      final oParts = openStr.toString().split(':').map(int.parse).toList();
      final cParts = closeStr.toString().split(':').map(int.parse).toList();
      final o = (oParts.isNotEmpty ? oParts[0] : 11) * 60 +
          (oParts.length > 1 ? oParts[1] : 0);
      final c = (cParts.isNotEmpty ? cParts[0] : 23) * 60 +
          (cParts.length > 1 ? cParts[1] : 0);

      if (c > o) {
        return cur >= o && cur < c;
      } else {
        return cur >= o || cur < c;
      }
    } catch (_) {
      return false;
    }
  }

  Future<void> _loadTenants() async {
    setState(() => _isLoadingStores = true);
    final tenants = await ApiService().fetchTenants();

    final user = widget.sessionService.currentUser;
    final phone = user?.phone.trim() ?? '';
    final name = user?.name.trim() ?? '';
    if (phone.length >= 7) {
      CartService().syncOrdersWithCloud(phone);
    } else if (name.length >= 4 &&
        name.toLowerCase() != 'cliente' &&
        name.toLowerCase() != 'invitado') {
      CartService().syncOrdersWithCloud(name);
    }

    if (mounted) {
      setState(() {
        _stores = tenants;
        _isLoadingStores = false;
      });
    }
  }

  Future<void> _loadCategories() async {
    try {
      final cats = await ApiService().fetchBusinessCategories();
      if (mounted && cats.isNotEmpty) {
        setState(() {
          _supabaseCategories = cats;
        });
      }
    } catch (_) {}
  }

  void _showOrderTrackingModal(DeliveryOrder order) {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => CustomerTrackingScreen(order: order),
      ),
    );
  }

  void _openUserProfile() {
    setState(() => _selectedTab = 3);
  }

  void _openNotificationsSheet(BuildContext context) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: widget.sessionService.isDarkMode
          ? const Color(0xFF0F172A)
          : Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) {
        return FutureBuilder<List<Map<String, dynamic>>>(
          future: ApiService().fetchNotifications(),
          builder: (context, snapshot) {
            final isDark = widget.sessionService.isDarkMode;
            final textColor = isDark ? Colors.white : const Color(0xFF0F172A);
            final filteredNotifs = (snapshot.data ?? [])
                .where(_isNotificationForCurrentUser)
                .toList();

            return Container(
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
              constraints: BoxConstraints(
                  maxHeight: MediaQuery.of(context).size.height * 0.75),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Row(
                        children: [
                          const Icon(Icons.notifications_active_rounded,
                              color: AppTheme.primary, size: 24),
                          const SizedBox(width: 8),
                          Text(
                            'Notificaciones & Cupones',
                            style: GoogleFonts.outfit(
                              fontSize: 18,
                              fontWeight: FontWeight.w800,
                              color: textColor,
                            ),
                          ),
                        ],
                      ),
                      IconButton(
                        icon: const Icon(Icons.close_rounded),
                        onPressed: () => Navigator.pop(ctx),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'Promociones exclusivas y cupones enviados para ti',
                    style: GoogleFonts.outfit(fontSize: 12, color: Colors.grey),
                  ),
                  const SizedBox(height: 16),
                  if (snapshot.connectionState == ConnectionState.waiting)
                    const Center(
                        child: Padding(
                            padding: EdgeInsets.all(32),
                            child: CircularProgressIndicator()))
                  else if (filteredNotifs.isEmpty)
                    Center(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 40),
                        child: Column(
                          children: [
                            const Text('🏷️', style: TextStyle(fontSize: 40)),
                            const SizedBox(height: 8),
                            Text(
                              'Sin notificaciones activas',
                              style: GoogleFonts.outfit(
                                  fontSize: 14,
                                  fontWeight: FontWeight.bold,
                                  color: textColor),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              'Los cupones y actualizaciones de tus pedidos aparecerán aquí.',
                              textAlign: TextAlign.center,
                              style: GoogleFonts.outfit(
                                  fontSize: 12, color: Colors.grey),
                            ),
                          ],
                        ),
                      ),
                    )
                  else
                    Expanded(
                      child: ListView.separated(
                        itemCount: filteredNotifs.length,
                        separatorBuilder: (_, __) => const SizedBox(height: 12),
                        itemBuilder: (context, idx) {
                          final notif = filteredNotifs[idx];
                          final couponCode =
                              notif['coupon_code'] ?? notif['couponCode'];
                          return Container(
                            padding: const EdgeInsets.all(14),
                            decoration: BoxDecoration(
                              color: isDark
                                  ? const Color(0xFF1E293B)
                                  : const Color(0xFFF8FAFC),
                              borderRadius: BorderRadius.circular(16),
                              border: Border.all(
                                color: isDark
                                    ? const Color(0xFF334155)
                                    : const Color(0xFFE2E8F0),
                              ),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  mainAxisAlignment:
                                      MainAxisAlignment.spaceBetween,
                                  children: [
                                    Expanded(
                                      child: Text(
                                        notif['title'] ?? 'Promoción Especial',
                                        style: GoogleFonts.outfit(
                                          fontWeight: FontWeight.w700,
                                          fontSize: 14,
                                          color: textColor,
                                        ),
                                      ),
                                    ),
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                          horizontal: 8, vertical: 3),
                                      decoration: BoxDecoration(
                                        color:
                                            AppTheme.primary.withOpacity(0.15),
                                        borderRadius: BorderRadius.circular(8),
                                      ),
                                      child: Text(
                                        'Pídetelo',
                                        style: GoogleFonts.outfit(
                                          fontSize: 10,
                                          fontWeight: FontWeight.w800,
                                          color: AppTheme.primary,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 6),
                                Text(
                                  notif['message'] ?? '',
                                  style: GoogleFonts.outfit(
                                      fontSize: 12,
                                      color: isDark
                                          ? Colors.grey[300]
                                          : Colors.grey[700]),
                                ),
                                if (couponCode != null &&
                                    couponCode.toString().isNotEmpty) ...[
                                  const SizedBox(height: 12),
                                  Row(
                                    mainAxisAlignment:
                                        MainAxisAlignment.spaceBetween,
                                    children: [
                                      Container(
                                        padding: const EdgeInsets.symmetric(
                                            horizontal: 10, vertical: 5),
                                        decoration: BoxDecoration(
                                          color: Colors.amber.withOpacity(0.15),
                                          borderRadius:
                                              BorderRadius.circular(8),
                                          border: Border.all(
                                              color: Colors.amber
                                                  .withOpacity(0.4)),
                                        ),
                                        child: Text(
                                          couponCode.toString().toUpperCase(),
                                          style: GoogleFonts.firaCode(
                                            fontWeight: FontWeight.w800,
                                            fontSize: 13,
                                            color: Colors.amber[800] ??
                                                Colors.amber,
                                          ),
                                        ),
                                      ),
                                      ElevatedButton.icon(
                                        onPressed: () {
                                          Clipboard.setData(ClipboardData(
                                              text: couponCode.toString()));
                                          ScaffoldMessenger.of(context)
                                              .showSnackBar(
                                            SnackBar(
                                              content: Text(
                                                  '¡Cupón "$couponCode" copiado!'),
                                              backgroundColor:
                                                  const Color(0xFF10B981),
                                              duration:
                                                  const Duration(seconds: 2),
                                            ),
                                          );
                                        },
                                        icon: const Icon(Icons.copy_rounded,
                                            size: 14),
                                        label: const Text('Copiar'),
                                        style: ElevatedButton.styleFrom(
                                          backgroundColor: AppTheme.primary,
                                          foregroundColor: Colors.white,
                                          padding: const EdgeInsets.symmetric(
                                              horizontal: 14, vertical: 6),
                                          textStyle: GoogleFonts.outfit(
                                              fontSize: 11,
                                              fontWeight: FontWeight.bold),
                                          shape: RoundedRectangleBorder(
                                              borderRadius:
                                                  BorderRadius.circular(10)),
                                        ),
                                      ),
                                    ],
                                  ),
                                ],
                              ],
                            ),
                          );
                        },
                      ),
                    ),
                ],
              ),
            );
          },
        );
      },
    );
  }

  void _showAllCategoriesSheet(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    final List<Map<String, dynamic>> categoriesList = [
      {
        'name': 'Todos',
        'icon': '✨',
        'filter': 'Todos',
        'desc': 'Todos los locales activos'
      },
    ];

    // Cargar categorías oficiales de Supabase
    if (_supabaseCategories.isNotEmpty) {
      for (final cat in _supabaseCategories) {
        final catName = (cat['name'] ?? '').toString().trim();
        if (catName.isEmpty) continue;
        final subcats = (cat['subcategories'] is List)
            ? (cat['subcategories'] as List).join(', ')
            : '';
        categoriesList.add({
          'name': catName,
          'icon':
              (cat['icon'] != null && cat['icon'].toString().trim().isNotEmpty)
                  ? cat['icon'].toString().trim()
                  : '🏷️',
          'filter': catName,
          'desc': cat['description']?.toString() ??
              (subcats.isNotEmpty ? subcats : 'Comercios de $catName'),
        });
      }
    }

    // Agregar categorías descubiertas de los comercios en vivo si no están en la lista
    for (final s in _stores) {
      final rawCat = (s['category'] ?? '').toString().trim();
      if (rawCat.isNotEmpty &&
          !categoriesList.any((c) =>
              c['name'].toString().toLowerCase() == rawCat.toLowerCase())) {
        categoriesList.add({
          'name': rawCat,
          'icon': '🏬',
          'filter': rawCat,
          'desc': 'Locales oficiales de $rawCat',
        });
      }
    }

    // Si aún está vacía o no hay conexión, mantener catálogo base
    if (categoriesList.length <= 1) {
      final fallbackList = [
        {
          'name': 'Restaurantes',
          'icon': '🍽️',
          'filter': 'Comida',
          'desc': 'Hamburguesas, pizzas, sushi y más'
        },
        {
          'name': 'Súper & Bodegones',
          'icon': '🛒',
          'filter': 'Markets',
          'desc': 'Víveres, compras y abastos'
        },
        {
          'name': 'Farmacias',
          'icon': '💊',
          'filter': 'Farmacias',
          'desc': 'Medicinas y artículos de salud'
        },
        {
          'name': 'Mascotas',
          'icon': '🐾',
          'filter': 'Mascotas',
          'desc': 'Alimento y accesorios'
        },
        {
          'name': 'Licores',
          'icon': '🍷',
          'filter': 'Licores',
          'desc': 'Cervezas, vinos y destilados'
        },
        {
          'name': 'Postres & Dulces',
          'icon': '🧁',
          'filter': 'Postres',
          'desc': 'Pastelería, helados y tortas'
        },
      ];
      categoriesList.addAll(fallbackList);
    }

    int countStoresFor(String filter) {
      if (filter == 'Todos') return _stores.length;
      final target = filter.toLowerCase().trim();
      return _stores.where((store) {
        final storeCat =
            (store['category'] ?? '').toString().toLowerCase().trim();
        final storeName = (store['name'] ?? '').toString().toLowerCase();
        final storeDesc = (store['tagline'] ?? store['description'] ?? '')
            .toString()
            .toLowerCase();
        if (target == 'comida' || target == 'restaurantes') {
          return storeCat.contains('hamburguesa') ||
              storeCat.contains('sushi') ||
              storeCat.contains('pizza') ||
              storeCat.contains('comida') ||
              storeCat.contains('grill') ||
              storeCat.contains('restauran');
        }
        if (target == 'farmacias') {
          return storeCat.contains('farma') ||
              storeCat.contains('salud') ||
              storeName.contains('farma');
        }
        if (target == 'markets' || target == 'súper') {
          return storeCat.contains('market') ||
              storeCat.contains('super') ||
              storeName.contains('market');
        }
        return storeCat.contains(target) ||
            target.contains(storeCat) ||
            storeName.contains(target) ||
            storeDesc.contains(target);
      }).length;
    }

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: isDark ? const Color(0xFF0F172A) : Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) {
        return DraggableScrollableSheet(
          initialChildSize: 0.75,
          minChildSize: 0.45,
          maxChildSize: 0.92,
          expand: false,
          builder: (_, scrollController) {
            return Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Column(
                children: [
                  const SizedBox(height: 12),
                  Center(
                    child: Container(
                      width: 44,
                      height: 5,
                      decoration: BoxDecoration(
                        color: isDark ? Colors.white24 : Colors.grey.shade300,
                        borderRadius: BorderRadius.circular(10),
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Explora por Categorías',
                            style: GoogleFonts.outfit(
                              fontSize: 18,
                              fontWeight: FontWeight.w800,
                              color: isDark
                                  ? Colors.white
                                  : const Color(0xFF0F172A),
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            'Selecciona una categoría para filtrar comercios',
                            style: GoogleFonts.outfit(
                              fontSize: 12,
                              color: isDark
                                  ? Colors.white60
                                  : const Color(0xFF64748B),
                            ),
                          ),
                        ],
                      ),
                      IconButton(
                        icon: const Icon(Icons.close_rounded),
                        onPressed: () => Navigator.pop(ctx),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  Expanded(
                    child: ListView.separated(
                      controller: scrollController,
                      itemCount: categoriesList.length,
                      separatorBuilder: (_, __) => const SizedBox(height: 8),
                      itemBuilder: (context, idx) {
                        final cat = categoriesList[idx];
                        final name = cat['name'] as String;
                        final icon = cat['icon'] as String;
                        final filter = cat['filter'] as String;
                        final desc = cat['desc'] as String;
                        final isSelected = _selectedCategory == filter;
                        final count = countStoresFor(filter);

                        return InkWell(
                          onTap: () {
                            setState(() => _selectedCategory = filter);
                            Navigator.pop(ctx);
                          },
                          borderRadius: BorderRadius.circular(16),
                          child: Container(
                            padding: const EdgeInsets.all(12),
                            decoration: BoxDecoration(
                              color: isSelected
                                  ? AppTheme.primary
                                      .withOpacity(isDark ? 0.2 : 0.08)
                                  : (isDark
                                      ? const Color(0xFF1E293B)
                                      : const Color(0xFFF8FAFC)),
                              borderRadius: BorderRadius.circular(16),
                              border: Border.all(
                                color: isSelected
                                    ? AppTheme.primary
                                    : (isDark
                                        ? Colors.white10
                                        : const Color(0xFFE2E8F0)),
                                width: isSelected ? 1.5 : 1.0,
                              ),
                            ),
                            child: Row(
                              children: [
                                Container(
                                  width: 44,
                                  height: 44,
                                  decoration: BoxDecoration(
                                    color: isDark
                                        ? const Color(0xFF0F172A)
                                        : Colors.white,
                                    borderRadius: BorderRadius.circular(12),
                                    boxShadow: [
                                      BoxShadow(
                                        color: Colors.black.withOpacity(0.04),
                                        blurRadius: 4,
                                      ),
                                    ],
                                  ),
                                  alignment: Alignment.center,
                                  child: Text(icon,
                                      style: const TextStyle(fontSize: 22)),
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Row(
                                        children: [
                                          Text(
                                            name,
                                            style: GoogleFonts.outfit(
                                              fontSize: 14,
                                              fontWeight: isSelected
                                                  ? FontWeight.w800
                                                  : FontWeight.w700,
                                              color: isSelected
                                                  ? AppTheme.primary
                                                  : (isDark
                                                      ? Colors.white
                                                      : const Color(
                                                          0xFF0F172A)),
                                            ),
                                          ),
                                          if (isSelected) ...[
                                            const SizedBox(width: 6),
                                            Container(
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                      horizontal: 6,
                                                      vertical: 2),
                                              decoration: BoxDecoration(
                                                color: AppTheme.primary,
                                                borderRadius:
                                                    BorderRadius.circular(6),
                                              ),
                                              child: Text(
                                                'Activo',
                                                style: GoogleFonts.outfit(
                                                  fontSize: 9,
                                                  fontWeight: FontWeight.w800,
                                                  color: Colors.white,
                                                ),
                                              ),
                                            ),
                                          ],
                                        ],
                                      ),
                                      const SizedBox(height: 2),
                                      Text(
                                        desc,
                                        style: GoogleFonts.outfit(
                                          fontSize: 11,
                                          color: isDark
                                              ? Colors.white54
                                              : const Color(0xFF64748B),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 9, vertical: 4),
                                  decoration: BoxDecoration(
                                    color: isDark
                                        ? Colors.white10
                                        : Colors.grey.shade200,
                                    borderRadius: BorderRadius.circular(20),
                                  ),
                                  child: Text(
                                    '$count',
                                    style: GoogleFonts.outfit(
                                      fontSize: 11,
                                      fontWeight: FontWeight.w700,
                                      color: isDark
                                          ? Colors.white70
                                          : const Color(0xFF334155),
                                    ),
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
              ),
            );
          },
        );
      },
    );
  }

  void _showOrderReceiptDialog(BuildContext context, DeliveryOrder order) {
    final isDark = widget.sessionService.isDarkMode;
    final receiptBg = isDark ? const Color(0xFF0F172A) : Colors.white;
    final receiptText = isDark ? Colors.white : const Color(0xFF0F172A);
    final receiptDivider = isDark ? Colors.white12 : const Color(0xFFE2E8F0);
    final receiptCardBg =
        isDark ? const Color(0xFF1E293B) : const Color(0xFFF8FAFC);

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: receiptBg,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      builder: (ctx) => Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Center(
              child: Container(
                width: 44,
                height: 4,
                decoration: BoxDecoration(
                  color: isDark ? Colors.white24 : Colors.black26,
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
            ),
            const SizedBox(height: 18),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      order.merchantName,
                      style: GoogleFonts.outfit(
                        fontSize: 18,
                        fontWeight: FontWeight.w800,
                        color: receiptText,
                      ),
                    ),
                    Text(
                      'Pedido: ${order.orderNumber}',
                      style: GoogleFonts.outfit(
                          fontSize: 12, color: const Color(0xFF94A3B8)),
                    ),
                  ],
                ),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  decoration: BoxDecoration(
                    color: (order.status == OrderDeliveryStatus.delivered
                            ? const Color(0xFF10B981)
                            : AppTheme.primary)
                        .withOpacity(0.15),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text(
                    order.status.label,
                    style: GoogleFonts.outfit(
                      fontSize: 11,
                      fontWeight: FontWeight.w800,
                      color: order.status == OrderDeliveryStatus.delivered
                          ? const Color(0xFF10B981)
                          : AppTheme.primary,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            Divider(color: receiptDivider),
            const SizedBox(height: 10),
            Text(
              'PLATILLOS DEL PEDIDO',
              style: GoogleFonts.outfit(
                fontSize: 11,
                fontWeight: FontWeight.w800,
                color: const Color(0xFF94A3B8),
                letterSpacing: 0.5,
              ),
            ),
            const SizedBox(height: 8),
            ...order.items.map((item) => Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        '${item.quantity}x ${item.product.name}',
                        style: GoogleFonts.outfit(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: receiptText,
                        ),
                      ),
                      Text(
                        '\$${item.totalPrice.toStringAsFixed(2)}',
                        style: GoogleFonts.outfit(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                          color: isDark ? Colors.white70 : Colors.black87,
                        ),
                      ),
                    ],
                  ),
                )),
            Divider(color: receiptDivider, height: 16),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text('Subtotal',
                    style: GoogleFonts.outfit(color: const Color(0xFF94A3B8))),
                Text('\$${order.subtotal.toStringAsFixed(2)}',
                    style: GoogleFonts.outfit(color: receiptText)),
              ],
            ),
            const SizedBox(height: 4),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text('Costo de Envío',
                    style: GoogleFonts.outfit(color: const Color(0xFF94A3B8))),
                Text('\$${order.deliveryFee.toStringAsFixed(2)}',
                    style: GoogleFonts.outfit(color: receiptText)),
              ],
            ),
            const SizedBox(height: 4),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  'Total Pagado',
                  style: GoogleFonts.outfit(
                      fontSize: 15,
                      fontWeight: FontWeight.w800,
                      color: receiptText),
                ),
                Text(
                  '\$${order.total.toStringAsFixed(2)}',
                  style: GoogleFonts.outfit(
                    fontSize: 16,
                    fontWeight: FontWeight.w900,
                    color: AppTheme.primary,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: receiptCardBg,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: receiptDivider),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Dirección de Entrega:',
                    style: GoogleFonts.outfit(
                        fontSize: 11, color: const Color(0xFF94A3B8)),
                  ),
                  Text(
                    order.customerAddress,
                    style: GoogleFonts.outfit(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                        color: receiptText),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'Método de Pago: ${order.paymentMethod}',
                    style: GoogleFonts.outfit(
                        fontSize: 12, color: AppTheme.amberAccent),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 20),
            if (order.status != OrderDeliveryStatus.delivered)
              ElevatedButton.icon(
                onPressed: () {
                  Navigator.pop(ctx);
                  _showOrderTrackingModal(order);
                },
                icon: const Icon(Icons.navigation_rounded),
                label: const Text('Rastrear en Vivo en el Mapa'),
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppTheme.primary,
                  minimumSize: const Size(double.infinity, 48),
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14)),
                ),
              )
            else
              OutlinedButton(
                onPressed: () => Navigator.pop(ctx),
                style: OutlinedButton.styleFrom(
                  foregroundColor: Colors.white,
                  side: const BorderSide(color: Colors.white24),
                  minimumSize: const Size(double.infinity, 48),
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14)),
                ),
                child: const Text('Cerrar'),
              ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final user = widget.sessionService.currentUser;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Scaffold(
      appBar: AppBar(
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
        titleSpacing: 8,
        leadingWidth: 48,
        leading: Padding(
          padding: const EdgeInsets.only(left: 12, top: 8, bottom: 8, right: 2),
          child: Container(
            decoration: BoxDecoration(
              color: isDark ? const Color(0xFF1E293B) : Colors.white,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color:
                    isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0),
                width: 1.2,
              ),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withOpacity(0.06),
                  blurRadius: 4,
                  offset: const Offset(0, 2),
                ),
              ],
            ),
            padding: const EdgeInsets.all(3.5),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: Image.asset(
                isDark
                    ? 'assets/images/logo-isotipo-dark.png'
                    : 'assets/images/logo-isotipo.png',
                fit: BoxFit.contain,
                filterQuality: FilterQuality.high,
                errorBuilder: (_, __, ___) => Image.asset(
                  'assets/images/logo-isotipo.png',
                  fit: BoxFit.contain,
                  errorBuilder: (_, __, ___) => Image.asset(
                    'assets/images/logo.png',
                    fit: BoxFit.contain,
                  ),
                ),
              ),
            ),
          ),
        ),
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  'ENTREGAR EN',
                  style: GoogleFonts.outfit(
                    fontSize: 9.5,
                    fontWeight: FontWeight.w700,
                    color: isDark
                        ? const Color(0xFF94A3B8)
                        : const Color(0xFF64748B),
                    letterSpacing: 0.5,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 1),
            AnimatedBuilder(
              animation: CartService(),
              builder: (context, _) {
                final addr = CartService().selectedAddress;
                return InkWell(
                  onTap: () {
                    Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => const SavedAddressesScreen(),
                      ),
                    );
                  },
                  borderRadius: BorderRadius.circular(6),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(Icons.location_on_rounded,
                          size: 14, color: AppTheme.primary),
                      const SizedBox(width: 3),
                      Flexible(
                        child: Text(
                          addr.title.isNotEmpty ? addr.title : 'Mi Dirección',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: GoogleFonts.outfit(
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                            color:
                                isDark ? Colors.white : const Color(0xFF0F172A),
                          ),
                        ),
                      ),
                      const SizedBox(width: 2),
                      Icon(
                        Icons.keyboard_arrow_down_rounded,
                        size: 16,
                        color: isDark
                            ? const Color(0xFF94A3B8)
                            : const Color(0xFF64748B),
                      ),
                    ],
                  ),
                );
              },
            ),
          ],
        ),
        actions: [
          Container(
            margin: const EdgeInsets.symmetric(vertical: 12),
            padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
            decoration: BoxDecoration(
              color: AppTheme.primary.withOpacity(0.12),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: AppTheme.primary.withOpacity(0.25)),
            ),
            alignment: Alignment.center,
            child: Text(
              'Bs. ${DolarApiService().officialRate.toStringAsFixed(2)}',
              style: GoogleFonts.outfit(
                fontSize: 10,
                fontWeight: FontWeight.w800,
                color: AppTheme.primary,
              ),
            ),
          ),
          Stack(
            alignment: Alignment.center,
            children: [
              IconButton(
                icon: const Icon(Icons.notifications_active_outlined,
                    color: AppTheme.primary, size: 22),
                tooltip: 'Notificaciones y Cupones',
                onPressed: () {
                  setState(() => _unreadNotificationsCount = 0);
                  _openNotificationsSheet(context);
                },
              ),
              if (_unreadNotificationsCount > 0)
                Positioned(
                  top: 8,
                  right: 8,
                  child: Container(
                    padding: const EdgeInsets.all(3),
                    decoration: const BoxDecoration(
                      color: Color(0xFFEF4444),
                      shape: BoxShape.circle,
                    ),
                    constraints:
                        const BoxConstraints(minWidth: 16, minHeight: 16),
                    child: Text(
                      '$_unreadNotificationsCount',
                      style: GoogleFonts.outfit(
                          color: Colors.white,
                          fontSize: 9,
                          fontWeight: FontWeight.w900),
                      textAlign: TextAlign.center,
                    ),
                  ),
                ),
            ],
          ),
          PopupMenuButton<String>(
            icon: Container(
              padding: const EdgeInsets.all(6),
              decoration: BoxDecoration(
                color:
                    isDark ? const Color(0xFF1E293B) : const Color(0xFFF1F5F9),
                shape: BoxShape.circle,
                border: Border.all(
                  color: isDark
                      ? const Color(0xFF334155)
                      : const Color(0xFFE2E8F0),
                ),
              ),
              child: const Icon(Icons.person_rounded,
                  size: 18, color: AppTheme.primary),
            ),
            tooltip: 'Opciones de Cuenta',
            onSelected: (val) {
              if (val == 'profile') {
                _openUserProfile();
              } else if (val == 'theme') {
                widget.sessionService.toggleTheme();
              } else if (val == 'logout') {
                widget.sessionService.logout();
                Navigator.of(context).pushAndRemoveUntil(
                  MaterialPageRoute(
                    builder: (_) => CustomerLoginScreen(
                        sessionService: widget.sessionService),
                  ),
                  (route) => false,
                );
              }
            },
            itemBuilder: (_) => [
              PopupMenuItem(
                value: 'profile',
                child: Row(
                  children: [
                    const Icon(Icons.account_circle_rounded,
                        size: 20, color: AppTheme.primary),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        user?.name.isNotEmpty == true
                            ? user!.name
                            : 'Mi Perfil',
                        overflow: TextOverflow.ellipsis,
                        style: GoogleFonts.outfit(fontWeight: FontWeight.w600),
                      ),
                    ),
                  ],
                ),
              ),
              PopupMenuItem(
                value: 'theme',
                child: Row(
                  children: [
                    Icon(
                      widget.sessionService.isDarkMode
                          ? Icons.wb_sunny_rounded
                          : Icons.nightlight_round,
                      size: 20,
                      color: widget.sessionService.isDarkMode
                          ? Colors.amber
                          : Colors.indigo,
                    ),
                    const SizedBox(width: 10),
                    Text(
                      widget.sessionService.isDarkMode
                          ? 'Modo Claro'
                          : 'Modo Oscuro',
                      style: GoogleFonts.outfit(fontWeight: FontWeight.w500),
                    ),
                  ],
                ),
              ),
              const PopupMenuDivider(),
              PopupMenuItem(
                value: 'logout',
                child: Row(
                  children: [
                    const Icon(Icons.logout_rounded,
                        size: 20, color: Colors.redAccent),
                    const SizedBox(width: 10),
                    Text(
                      'Cerrar Sesión',
                      style: GoogleFonts.outfit(
                        fontWeight: FontWeight.w600,
                        color: Colors.redAccent,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ],
      ),
      body: AnimatedBuilder(
        animation: Listenable.merge([widget.sessionService, CartService()]),
        builder: (context, _) {
          switch (_selectedTab) {
            case 1:
              return _buildOrdersHistoryTab(isDark);
            case 2:
              return _buildFavoritesTab(isDark);
            case 3:
              return UserProfileScreen(sessionService: widget.sessionService);
            case 0:
            default:
              return _buildCatalogTab(isDark);
          }
        },
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _selectedTab,
        onDestinationSelected: (idx) {
          setState(() => _selectedTab = idx);
          if (idx == 2) {
            widget.sessionService.syncFavoritesWithCloud();
          }
        },
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.storefront_outlined),
            selectedIcon: Icon(Icons.storefront_rounded),
            label: 'Explorar',
          ),
          NavigationDestination(
            icon: Icon(Icons.receipt_long_outlined),
            selectedIcon: Icon(Icons.receipt_long_rounded),
            label: 'Pedidos',
          ),
          NavigationDestination(
            icon: Icon(Icons.favorite_outline_rounded),
            selectedIcon: Icon(Icons.favorite_rounded),
            label: 'Favoritos',
          ),
          NavigationDestination(
            icon: Icon(Icons.person_outline_rounded),
            selectedIcon: Icon(Icons.person_rounded),
            label: 'Perfil',
          ),
        ],
      ),
    );
  }

  // --- TAB 0: EXPLORAR COMERCIOS ---
  Widget _buildCatalogTab(bool isDark) {
    final cart = CartService();
    final activeOrder = cart.activeOrder;

    return Stack(
      children: [
        RefreshIndicator(
          onRefresh: _loadTenants,
          color: AppTheme.primary,
          child: SingleChildScrollView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 90),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // Floating Active Order Radar Banner
                if (activeOrder != null &&
                    activeOrder.status != OrderDeliveryStatus.delivered)
                  GestureDetector(
                    onTap: () => _showOrderTrackingModal(activeOrder),
                    child: Container(
                      margin: const EdgeInsets.only(bottom: 16),
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          colors: [
                            AppTheme.primary,
                            AppTheme.primary.withOpacity(0.85),
                          ],
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                        ),
                        borderRadius: BorderRadius.circular(18),
                        boxShadow: [
                          BoxShadow(
                            color: AppTheme.primary.withOpacity(0.3),
                            blurRadius: 14,
                            offset: const Offset(0, 6),
                          ),
                        ],
                      ),
                      child: Row(
                        children: [
                          Container(
                            width: 44,
                            height: 44,
                            decoration: BoxDecoration(
                              color: Colors.white.withOpacity(0.2),
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: const Icon(Icons.delivery_dining_rounded,
                                color: Colors.white, size: 26),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  activeOrder.status ==
                                          OrderDeliveryStatus.onTheWay
                                      ? 'En camino (${activeOrder.orderNumber})'
                                      : activeOrder.status ==
                                              OrderDeliveryStatus.atMerchant
                                          ? 'En el local (${activeOrder.orderNumber})'
                                          : activeOrder.status ==
                                                  OrderDeliveryStatus.assigned
                                              ? 'Repartidor asignado (${activeOrder.orderNumber})'
                                              : activeOrder.status ==
                                                      OrderDeliveryStatus
                                                          .preparing
                                                  ? 'En preparación (${activeOrder.orderNumber})'
                                                  : 'Pedido recibido (${activeOrder.orderNumber})',
                                  style: GoogleFonts.outfit(
                                    color: Colors.white,
                                    fontSize: 13.5,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                                Text(
                                  activeOrder.status ==
                                          OrderDeliveryStatus.onTheWay
                                      ? '${activeOrder.riderName.isNotEmpty ? activeOrder.riderName : "Repartidor"} en ruta a tu ubicación'
                                      : activeOrder.status ==
                                              OrderDeliveryStatus.atMerchant
                                          ? '¡${activeOrder.riderName.isNotEmpty ? activeOrder.riderName : "El repartidor"} llegó al local a retirar!'
                                          : activeOrder.status ==
                                                  OrderDeliveryStatus.assigned
                                              ? '${activeOrder.riderName.isNotEmpty ? activeOrder.riderName : "Repartidor"} asignado • Yendo al comercio'
                                              : activeOrder.status ==
                                                      OrderDeliveryStatus
                                                          .preparing
                                                  ? 'Cocina preparando tu orden'
                                                  : 'Esperando confirmación del comercio',
                                  style: GoogleFonts.outfit(
                                    color: Colors.white.withOpacity(0.9),
                                    fontSize: 11.5,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 10, vertical: 6),
                            decoration: BoxDecoration(
                              color: Colors.white,
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: Text(
                              'Ver Mapa',
                              style: GoogleFonts.outfit(
                                fontSize: 11,
                                fontWeight: FontWeight.w800,
                                color: AppTheme.primary,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),

                // Search Bar
                TextField(
                  controller: _searchController,
                  onChanged: _onSearchChanged,
                  decoration: InputDecoration(
                    hintText: '¿Qué te gustaría pedir hoy?',
                    prefixIcon: const Icon(Icons.search_rounded, size: 20),
                    suffixIcon: _searchQuery.isNotEmpty
                        ? IconButton(
                            icon: const Icon(Icons.clear_rounded, size: 18),
                            onPressed: () {
                              _searchController.clear();
                              setState(() {
                                _searchQuery = '';
                              });
                            },
                          )
                        : Container(
                            margin: const EdgeInsets.all(6),
                            padding: const EdgeInsets.all(6),
                            decoration: BoxDecoration(
                              color: AppTheme.primary.withOpacity(0.12),
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: const Icon(Icons.tune_rounded,
                                size: 18, color: AppTheme.primary),
                          ),
                  ),
                ),

                const SizedBox(height: 16),

                // 1. CATEGORÍAS CON ICONOS EN FONDO GRIS SUAVE
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      'Explora por categoría',
                      style: GoogleFonts.outfit(
                        fontSize: 16,
                        fontWeight: FontWeight.w800,
                        color: isDark ? Colors.white : const Color(0xFF0F172A),
                      ),
                    ),
                    TextButton.icon(
                      onPressed: () => _showAllCategoriesSheet(context),
                      icon: const Icon(Icons.grid_view_rounded,
                          size: 14, color: AppTheme.primary),
                      label: Text(
                        'Ver todos',
                        style: GoogleFonts.outfit(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: AppTheme.primary,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),

                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      {'name': 'Todos', 'icon': '✨', 'filter': 'Todos'},
                      {
                        'name': 'Restaurantes',
                        'icon': '🍽️',
                        'filter': 'Comida'
                      },
                      {'name': 'Súper', 'icon': '🛒', 'filter': 'Markets'},
                      {
                        'name': 'Farmacias',
                        'icon': '💊',
                        'filter': 'Farmacias'
                      },
                      {'name': 'Mascotas', 'icon': '🐾', 'filter': 'Mascotas'},
                      {'name': 'Licores', 'icon': '🍷', 'filter': 'Licores'},
                      {'name': 'Postres', 'icon': '🧁', 'filter': 'Postres'},
                    ].map((catData) {
                      final name = catData['name'] as String;
                      final icon = catData['icon'] as String;
                      final filter = catData['filter'] as String;
                      final isSelected = _selectedCategory == filter;

                      return Padding(
                        padding: const EdgeInsets.only(right: 10),
                        child: InkWell(
                          borderRadius: BorderRadius.circular(16),
                          onTap: () =>
                              setState(() => _selectedCategory = filter),
                          child: AnimatedContainer(
                            duration: const Duration(milliseconds: 150),
                            width: 76,
                            height: 76,
                            decoration: BoxDecoration(
                              color: isSelected
                                  ? (isDark
                                      ? AppTheme.darkSurface
                                      : Colors.white)
                                  : (isDark
                                      ? const Color(0xFF1E293B)
                                      : const Color(0xFFF1F5F9)),
                              borderRadius: BorderRadius.circular(16),
                              border: Border.all(
                                color: isSelected
                                    ? AppTheme.primary
                                    : (isDark
                                        ? Colors.white10
                                        : const Color(0xFFE2E8F0)),
                                width: isSelected ? 2.0 : 1.0,
                              ),
                              boxShadow: isSelected
                                  ? [
                                      BoxShadow(
                                        color:
                                            AppTheme.primary.withOpacity(0.2),
                                        blurRadius: 8,
                                        offset: const Offset(0, 3),
                                      ),
                                    ]
                                  : null,
                            ),
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Text(icon,
                                    style: const TextStyle(fontSize: 24)),
                                const SizedBox(height: 4),
                                Text(
                                  name,
                                  style: GoogleFonts.outfit(
                                    fontSize: 10.5,
                                    fontWeight: isSelected
                                        ? FontWeight.w800
                                        : FontWeight.w600,
                                    color: isSelected
                                        ? AppTheme.primary
                                        : (isDark
                                            ? Colors.white70
                                            : const Color(0xFF475569)),
                                  ),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ],
                            ),
                          ),
                        ),
                      );
                    }).toList(),
                  ),
                ),

                // 2. BANNERS PROMOCIONALES / FLASH (SLIDER HORIZONTAL)
                if (_banners.isNotEmpty) ...[
                  const SizedBox(height: 18),
                  SizedBox(
                    height: 155,
                    child: PageView.builder(
                      controller: _bannerController,
                      itemCount: _banners.length,
                      onPageChanged: (index) {
                        setState(() => _currentBannerIndex = index);
                      },
                      itemBuilder: (context, index) {
                        final b = _banners[index];
                        return Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 2),
                          child: GestureDetector(
                            onTap: () => _onBannerTapped(b),
                            child: Container(
                              padding: const EdgeInsets.all(16),
                              decoration: BoxDecoration(
                                gradient: LinearGradient(
                                  colors: [
                                    _parseHexColor(b.bgGradientStart,
                                        fallback: const Color(0xFFF97316)),
                                    _parseHexColor(b.bgGradientEnd,
                                        fallback: const Color(0xFFEA580C)),
                                  ],
                                  begin: Alignment.topLeft,
                                  end: Alignment.bottomRight,
                                ),
                                borderRadius: BorderRadius.circular(20),
                                boxShadow: [
                                  BoxShadow(
                                    color: const Color(0xFFEA580C)
                                        .withOpacity(0.35),
                                    blurRadius: 14,
                                    offset: const Offset(0, 5),
                                  ),
                                ],
                              ),
                              child: Row(
                                children: [
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      mainAxisAlignment:
                                          MainAxisAlignment.center,
                                      children: [
                                        if (b.badgeText != null &&
                                            b.badgeText!.isNotEmpty)
                                          Container(
                                            padding: const EdgeInsets.symmetric(
                                                horizontal: 8, vertical: 3),
                                            margin: const EdgeInsets.only(
                                                bottom: 6),
                                            decoration: BoxDecoration(
                                              color: Colors.white
                                                  .withOpacity(0.22),
                                              borderRadius:
                                                  BorderRadius.circular(8),
                                            ),
                                            child: Text(
                                              b.badgeText!,
                                              style: GoogleFonts.outfit(
                                                  fontSize: 9.5,
                                                  fontWeight: FontWeight.w800,
                                                  color: Colors.white),
                                            ),
                                          ),
                                        Text(
                                          b.title,
                                          maxLines: 2,
                                          overflow: TextOverflow.ellipsis,
                                          style: GoogleFonts.outfit(
                                              fontSize: 17,
                                              fontWeight: FontWeight.w900,
                                              color: Colors.white,
                                              height: 1.15),
                                        ),
                                        if (b.subtitle.isNotEmpty) ...[
                                          const SizedBox(height: 3),
                                          Text(
                                            b.subtitle,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: GoogleFonts.outfit(
                                                fontSize: 11.5,
                                                color: Colors.white
                                                    .withOpacity(0.92)),
                                          ),
                                        ],
                                        const SizedBox(height: 8),
                                        Row(
                                          children: [
                                            if (b.couponCode != null &&
                                                b.couponCode!.isNotEmpty)
                                              Container(
                                                padding:
                                                    const EdgeInsets.symmetric(
                                                        horizontal: 8,
                                                        vertical: 3.5),
                                                margin: const EdgeInsets.only(
                                                    right: 8),
                                                decoration: BoxDecoration(
                                                  color: Colors.black
                                                      .withOpacity(0.25),
                                                  borderRadius:
                                                      BorderRadius.circular(8),
                                                ),
                                                child: Text(
                                                  'Cupón: ' + b.couponCode!,
                                                  style: GoogleFonts.outfit(
                                                      fontSize: 10.5,
                                                      fontWeight:
                                                          FontWeight.w800,
                                                      color: const Color(
                                                          0xFFFDE047)),
                                                ),
                                              ),
                                            Container(
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                      horizontal: 10,
                                                      vertical: 5),
                                              decoration: BoxDecoration(
                                                color: Colors.white,
                                                borderRadius:
                                                    BorderRadius.circular(8),
                                              ),
                                              child: Text(
                                                b.buttonText ?? 'Pedir ahora',
                                                style: GoogleFonts.outfit(
                                                    fontSize: 11,
                                                    fontWeight: FontWeight.w800,
                                                    color: const Color(
                                                        0xFFEA580C)),
                                              ),
                                            ),
                                          ],
                                        ),
                                      ],
                                    ),
                                  ),
                                  if (b.imageUrl != null &&
                                      b.imageUrl!.isNotEmpty) ...[
                                    const SizedBox(width: 10),
                                    ClipRRect(
                                      borderRadius: BorderRadius.circular(14),
                                      child: Image.network(
                                        b.imageUrl!,
                                        width: 80,
                                        height: 80,
                                        fit: BoxFit.cover,
                                        errorBuilder: (_, __, ___) =>
                                            const SizedBox(),
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                  if (_banners.length > 1) ...[
                    const SizedBox(height: 8),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: List.generate(_banners.length, (i) {
                        final isActive = i == _currentBannerIndex;
                        return AnimatedContainer(
                          duration: const Duration(milliseconds: 250),
                          margin: const EdgeInsets.symmetric(horizontal: 3),
                          width: isActive ? 20 : 6,
                          height: 6,
                          decoration: BoxDecoration(
                            color: isActive
                                ? const Color(0xFFFF521B)
                                : Colors.grey.withOpacity(0.35),
                            borderRadius: BorderRadius.circular(3),
                          ),
                        );
                      }),
                    ),
                  ],
                ],

                // 3. COMERCIOS DESTACADOS (TOP SELECCIÓN)
                Builder(
                  builder: (_) {
                    final featured = _stores
                        .where((s) =>
                            s['isFeatured'] == true || s['is_featured'] == true)
                        .toList();
                    if (featured.isEmpty) return const SizedBox.shrink();

                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const SizedBox(height: 20),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Row(
                              children: [
                                const Text('⭐ ',
                                    style: TextStyle(fontSize: 16)),
                                Text(
                                  'Comercios Destacados',
                                  style: GoogleFonts.outfit(
                                      fontSize: 16,
                                      fontWeight: FontWeight.w800),
                                ),
                                const SizedBox(width: 8),
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 6, vertical: 2),
                                  decoration: BoxDecoration(
                                    color: const Color(0xFFF59E0B)
                                        .withOpacity(0.15),
                                    borderRadius: BorderRadius.circular(6),
                                  ),
                                  child: Text(
                                    'TOP SELECCIÓN',
                                    style: GoogleFonts.outfit(
                                        fontSize: 9,
                                        fontWeight: FontWeight.w900,
                                        color: const Color(0xFFF59E0B)),
                                  ),
                                ),
                              ],
                            ),
                            Text(
                              '${featured.length} destacados',
                              style: GoogleFonts.outfit(
                                  fontSize: 11.5,
                                  color: isDark
                                      ? const Color(0xFF94A3B8)
                                      : const Color(0xFF64748B)),
                            ),
                          ],
                        ),
                        const SizedBox(height: 10),
                        SizedBox(
                          height: 185,
                          child: ListView.separated(
                            scrollDirection: Axis.horizontal,
                            itemCount: featured.length,
                            separatorBuilder: (_, __) =>
                                const SizedBox(width: 12),
                            itemBuilder: (ctx, fIdx) {
                              final fStore = featured[fIdx];
                              return _buildFeaturedStoreCard(fStore, isDark);
                            },
                          ),
                        ),
                      ],
                    );
                  },
                ),

                const SizedBox(height: 20),

                // Section Header & View switcher (Grid vs List)
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Comercios Disponibles',
                          style: GoogleFonts.outfit(
                              fontSize: 17, fontWeight: FontWeight.w700),
                        ),
                        Text(
                          '${_stores.length} disponibles',
                          style: GoogleFonts.outfit(
                            fontSize: 12,
                            color: isDark
                                ? const Color(0xFF94A3B8)
                                : const Color(0xFF64748B),
                          ),
                        ),
                      ],
                    ),

                    // 8. STORE VIEW SWITCHER (CARDS vs LIST)
                    Container(
                      decoration: BoxDecoration(
                        color: isDark
                            ? AppTheme.darkSurface
                            : const Color(0xFFF1F5F9),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(
                            color: isDark
                                ? AppTheme.darkBorder
                                : AppTheme.lightBorder),
                      ),
                      padding: const EdgeInsets.all(2),
                      child: Row(
                        children: [
                          InkWell(
                            onTap: () =>
                                setState(() => _isStoreGridView = false),
                            borderRadius: BorderRadius.circular(8),
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 8, vertical: 4),
                              decoration: BoxDecoration(
                                color: !_isStoreGridView
                                    ? AppTheme.primary
                                    : Colors.transparent,
                                borderRadius: BorderRadius.circular(8),
                              ),
                              child: Icon(Icons.view_list_rounded,
                                  size: 16,
                                  color: !_isStoreGridView
                                      ? Colors.white
                                      : (isDark
                                          ? Colors.white70
                                          : const Color(0xFF64748B))),
                            ),
                          ),
                          InkWell(
                            onTap: () =>
                                setState(() => _isStoreGridView = true),
                            borderRadius: BorderRadius.circular(8),
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 8, vertical: 4),
                              decoration: BoxDecoration(
                                color: _isStoreGridView
                                    ? AppTheme.primary
                                    : Colors.transparent,
                                borderRadius: BorderRadius.circular(8),
                              ),
                              child: Icon(Icons.grid_view_rounded,
                                  size: 16,
                                  color: _isStoreGridView
                                      ? Colors.white
                                      : (isDark
                                          ? Colors.white70
                                          : const Color(0xFF64748B))),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),

                // 6. SKELETON LOADERS & STORE LIST
                if (_isLoadingStores)
                  _buildStoreSkeletons(isDark)
                else if (_filterStores().isEmpty)
                  Container(
                    padding: const EdgeInsets.symmetric(
                        vertical: 40, horizontal: 20),
                    alignment: Alignment.center,
                    child: Column(
                      children: [
                        const Text('🏪', style: TextStyle(fontSize: 44)),
                        const SizedBox(height: 12),
                        Text(
                          'No hay comercios en esta categoría',
                          style: GoogleFonts.outfit(
                              fontSize: 16, fontWeight: FontWeight.w700),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          'Prueba cambiando de categoría o explorando todos los locales',
                          style: GoogleFonts.outfit(
                              fontSize: 12.5, color: const Color(0xFF94A3B8)),
                          textAlign: TextAlign.center,
                        ),
                        const SizedBox(height: 16),
                        ElevatedButton.icon(
                          onPressed: () {
                            setState(() => _selectedCategory = 'Todos');
                            _loadTenants();
                          },
                          icon: const Icon(Icons.refresh_rounded, size: 16),
                          label: const Text('Ver todos los comercios'),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: AppTheme.primary,
                            foregroundColor: Colors.white,
                            shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(12)),
                          ),
                        ),
                      ],
                    ),
                  )
                else ...[
                  ..._filterStores().map((store) {
                    if (_isStoreGridView) {
                      return _buildStoreGridCard(store, isDark);
                    } else {
                      return _buildStoreListCard(store, isDark);
                    }
                  }),
                ],
              ],
            ),
          ),
        ),

        // Floating Cart Bar (if items in cart)
        Positioned(
          left: 16,
          right: 16,
          bottom: 12,
          child: AnimatedBuilder(
            animation: CartService(),
            builder: (context, _) {
              if (cart.items.isEmpty) return const SizedBox.shrink();

              return Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                decoration: BoxDecoration(
                  gradient: const LinearGradient(
                    colors: [Color(0xFFEA580C), Color(0xFFF97316)],
                  ),
                  borderRadius: BorderRadius.circular(20),
                  boxShadow: [
                    BoxShadow(
                      color: const Color(0xFFEA580C).withOpacity(0.35),
                      blurRadius: 16,
                      offset: const Offset(0, 6),
                    ),
                  ],
                ),
                child: InkWell(
                  onTap: () {
                    showModalBottomSheet(
                      context: context,
                      isScrollControlled: true,
                      backgroundColor: Colors.transparent,
                      builder: (_) => const CheckoutSheet(),
                    );
                  },
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.all(8),
                            decoration: BoxDecoration(
                              color: Colors.white.withOpacity(0.2),
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: const Icon(Icons.shopping_bag_rounded,
                                color: Colors.white, size: 20),
                          ),
                          const SizedBox(width: 12),
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                '${cart.totalItemCount} productos',
                                style: GoogleFonts.outfit(
                                  fontSize: 14,
                                  fontWeight: FontWeight.w800,
                                  color: Colors.white,
                                ),
                              ),
                              Text(
                                '\$${cart.grandTotal.toStringAsFixed(2)} total',
                                style: GoogleFonts.outfit(
                                  fontSize: 12,
                                  color: Colors.white70,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                      Row(
                        children: [
                          Text(
                            'Ver Carrito',
                            style: GoogleFonts.outfit(
                              fontSize: 14,
                              fontWeight: FontWeight.w800,
                              color: Colors.white,
                            ),
                          ),
                          const SizedBox(width: 4),
                          const Icon(Icons.chevron_right_rounded,
                              color: Colors.white),
                        ],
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

  // --- TAB 1: HISTORIAL DE PEDIDOS REALES ---
  Widget _buildOrdersHistoryTab(bool isDark) {
    final cart = CartService();
    final orders = cart.orderHistory;

    return SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                'Mis Pedidos Realizados',
                style: GoogleFonts.outfit(
                    fontSize: 18, fontWeight: FontWeight.w800),
              ),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  color: AppTheme.primary.withOpacity(0.12),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  '${orders.length} pedidos',
                  style: GoogleFonts.outfit(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: AppTheme.primary,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          if (orders.isEmpty)
            Container(
              padding: const EdgeInsets.all(32),
              decoration: BoxDecoration(
                color: isDark ? AppTheme.darkSurface : Colors.white,
                borderRadius: BorderRadius.circular(20),
                border: Border.all(
                    color: isDark ? AppTheme.darkBorder : AppTheme.lightBorder),
              ),
              child: Center(
                child: Column(
                  children: [
                    const Icon(Icons.receipt_long_outlined,
                        size: 48, color: Colors.grey),
                    const SizedBox(height: 12),
                    Text(
                      'No tienes pedidos realizados aún',
                      style: GoogleFonts.outfit(
                          fontSize: 16, fontWeight: FontWeight.w700),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      'Explora nuestros comercios y confirma tu primer platillo',
                      textAlign: TextAlign.center,
                      style: GoogleFonts.outfit(
                          fontSize: 13, color: const Color(0xFF94A3B8)),
                    ),
                    const SizedBox(height: 16),
                    ElevatedButton(
                      onPressed: () => setState(() => _selectedTab = 0),
                      style: ElevatedButton.styleFrom(
                          backgroundColor: AppTheme.primary),
                      child: const Text('Explorar Comercios'),
                    ),
                  ],
                ),
              ),
            )
          else
            ...orders.map((order) {
              final isDelivered = order.status == OrderDeliveryStatus.delivered;

              return Container(
                margin: const EdgeInsets.only(bottom: 12),
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: isDark ? AppTheme.darkSurface : Colors.white,
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(
                    color: isDelivered
                        ? (isDark ? AppTheme.darkBorder : AppTheme.lightBorder)
                        : AppTheme.primary.withOpacity(0.5),
                    width: isDelivered ? 1.0 : 1.5,
                  ),
                ),
                child: InkWell(
                  onTap: () => _showOrderReceiptDialog(context, order),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.center,
                        children: [
                          Container(
                            padding: const EdgeInsets.all(8),
                            decoration: BoxDecoration(
                              color: (isDelivered
                                      ? const Color(0xFF10B981)
                                      : AppTheme.primary)
                                  .withOpacity(0.12),
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: Icon(
                              isDelivered
                                  ? Icons.check_circle_rounded
                                  : Icons.moped_rounded,
                              color: isDelivered
                                  ? const Color(0xFF10B981)
                                  : AppTheme.primary,
                              size: 20,
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  order.merchantName,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: GoogleFonts.outfit(
                                      fontSize: 14.5,
                                      fontWeight: FontWeight.w700),
                                ),
                                Text(
                                  order.orderNumber,
                                  style: GoogleFonts.outfit(
                                      fontSize: 11.5,
                                      color: const Color(0xFF94A3B8)),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 8),
                          Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 8, vertical: 4),
                            decoration: BoxDecoration(
                              color: (isDelivered
                                      ? const Color(0xFF10B981)
                                      : AppTheme.primary)
                                  .withOpacity(0.12),
                              borderRadius: BorderRadius.circular(8),
                              border: Border.all(
                                color: (isDelivered
                                        ? const Color(0xFF10B981)
                                        : AppTheme.primary)
                                    .withOpacity(0.3),
                              ),
                            ),
                            child: Text(
                              order.status.shortLabel,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: GoogleFonts.outfit(
                                fontSize: 11,
                                fontWeight: FontWeight.w700,
                                color: isDelivered
                                    ? const Color(0xFF10B981)
                                    : AppTheme.primary,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      Text(
                        '${order.items.length} items • Total: \$${order.total.toStringAsFixed(2)} • ${order.paymentMethod}',
                        style: GoogleFonts.outfit(
                            fontSize: 12, fontWeight: FontWeight.w600),
                      ),
                      const SizedBox(height: 12),
                      SizedBox(
                        height: 38,
                        child: Row(
                          children: [
                            if (!isDelivered) ...[
                              Expanded(
                                flex: 6,
                                child: ElevatedButton.icon(
                                  onPressed: () =>
                                      _showOrderTrackingModal(order),
                                  icon: const Icon(Icons.navigation_rounded,
                                      size: 15),
                                  label: Text(
                                    'Rastrear en Vivo',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: GoogleFonts.outfit(
                                        fontSize: 12,
                                        fontWeight: FontWeight.w700),
                                  ),
                                  style: ElevatedButton.styleFrom(
                                    backgroundColor: AppTheme.primary,
                                    foregroundColor: Colors.white,
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 10),
                                    shape: RoundedRectangleBorder(
                                        borderRadius:
                                            BorderRadius.circular(10)),
                                  ),
                                ),
                              ),
                              const SizedBox(width: 8),
                            ],
                            Expanded(
                              flex: isDelivered ? 1 : 5,
                              child: OutlinedButton.icon(
                                onPressed: () =>
                                    _showOrderReceiptDialog(context, order),
                                icon: const Icon(Icons.receipt_long_rounded,
                                    size: 15),
                                label: Text(
                                  'Ver Detalle',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: GoogleFonts.outfit(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w600),
                                ),
                                style: OutlinedButton.styleFrom(
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 10),
                                  shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(10)),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              );
            }),
        ],
      ),
    );
  }

  // --- TAB 2: COMERCIOS FAVORITOS ---
  Widget _buildFavoritesTab(bool isDark) {
    final favoriteStores = _stores
        .where((s) => widget.sessionService.isFavorite(
              s['id']?.toString() ?? '',
              slug: s['slug']?.toString(),
            ))
        .toList();

    return SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                'Tus Comercios Favoritos',
                style: GoogleFonts.outfit(
                    fontSize: 18, fontWeight: FontWeight.w800),
              ),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  color: const Color(0xFFEF4444).withOpacity(0.12),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  '${favoriteStores.length} favoritos',
                  style: GoogleFonts.outfit(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: const Color(0xFFEF4444),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          if (favoriteStores.isEmpty)
            Container(
              padding: const EdgeInsets.all(32),
              decoration: BoxDecoration(
                color: isDark ? AppTheme.darkSurface : Colors.white,
                borderRadius: BorderRadius.circular(20),
                border: Border.all(
                    color: isDark ? AppTheme.darkBorder : AppTheme.lightBorder),
              ),
              child: Center(
                child: Column(
                  children: [
                    const Icon(Icons.favorite_border_rounded,
                        size: 48, color: Color(0xFFEF4444)),
                    const SizedBox(height: 12),
                    Text(
                      'No tienes favoritos guardados',
                      style: GoogleFonts.outfit(
                          fontSize: 16, fontWeight: FontWeight.w700),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      'Toca el corazón en cualquier comercio para tenerlo siempre a mano',
                      textAlign: TextAlign.center,
                      style: GoogleFonts.outfit(
                          fontSize: 13, color: const Color(0xFF94A3B8)),
                    ),
                    const SizedBox(height: 16),
                    ElevatedButton(
                      onPressed: () => setState(() => _selectedTab = 0),
                      style: ElevatedButton.styleFrom(
                          backgroundColor: AppTheme.primary),
                      child: const Text('Explorar Comercios'),
                    ),
                  ],
                ),
              ),
            )
          else
            ...favoriteStores.map((store) {
              return Container(
                margin: const EdgeInsets.only(bottom: 12),
                decoration: BoxDecoration(
                  color: isDark ? AppTheme.darkSurface : Colors.white,
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(
                      color:
                          isDark ? AppTheme.darkBorder : AppTheme.lightBorder),
                ),
                child: ListTile(
                  contentPadding: const EdgeInsets.all(12),
                  leading: _buildAdaptiveImage(
                    store['imageUrl'],
                    width: 56,
                    height: 56,
                    fit: BoxFit.cover,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  title: Text(
                    store['name'],
                    style: GoogleFonts.outfit(
                        fontSize: 15, fontWeight: FontWeight.w700),
                  ),
                  subtitle: Text(
                    '${store['category']} • Envío ${store['fee']}',
                    style: GoogleFonts.outfit(
                        fontSize: 12, color: const Color(0xFF94A3B8)),
                  ),
                  trailing: IconButton(
                    icon: const Icon(Icons.favorite_rounded,
                        color: Color(0xFFEF4444)),
                    onPressed: () async {
                      await widget.sessionService.toggleFavorite(
                        store['id']?.toString() ?? '',
                        slug: store['slug']?.toString(),
                      );
                      if (mounted) setState(() {});
                    },
                  ),
                  onTap: () {
                    Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => StoreDetailScreen(
                          storeData: store,
                          sessionService: widget.sessionService,
                        ),
                      ),
                    );
                  },
                ),
              );
            }),
        ],
      ),
    );
  }

  Widget _buildAdaptiveImage(String? rawUrl,
      {double? width,
      double? height,
      BoxFit fit = BoxFit.cover,
      BorderRadius? borderRadius}) {
    Widget imageWidget;
    final url = (rawUrl ?? '').trim();
    if (url.startsWith('data:image')) {
      try {
        final commaIdx = url.indexOf(',');
        final base64Str = commaIdx != -1 ? url.substring(commaIdx + 1) : url;
        final bytes = base64Decode(base64Str);
        imageWidget = Image.memory(
          bytes,
          width: width,
          height: height,
          fit: fit,
          errorBuilder: (_, __, ___) => Container(
              width: width,
              height: height,
              color: Colors.grey.shade300,
              child: const Icon(Icons.store, color: Colors.grey)),
        );
      } catch (_) {
        imageWidget = Container(
            width: width,
            height: height,
            color: Colors.grey.shade300,
            child: const Icon(Icons.store, color: Colors.grey));
      }
    } else if (url.startsWith('http://') || url.startsWith('https://')) {
      imageWidget = Image.network(
        url,
        width: width,
        height: height,
        fit: fit,
        errorBuilder: (_, __, ___) => Container(
            width: width,
            height: height,
            color: Colors.grey.shade300,
            child: const Icon(Icons.store, color: Colors.grey)),
      );
    } else {
      imageWidget = Container(
        width: width,
        height: height,
        color: Colors.grey.shade300,
        child: const Icon(Icons.restaurant, color: Colors.grey),
      );
    }

    if (borderRadius != null) {
      return ClipRRect(borderRadius: borderRadius, child: imageWidget);
    }
    return imageWidget;
  }

  List<Map<String, dynamic>> _filterStores() {
    final selectedAddr = CartService().selectedAddress;

    // 1. Filtrado por búsqueda de texto
    List<Map<String, dynamic>> searchFiltered = _stores;
    if (_searchQuery.isNotEmpty) {
      searchFiltered = _stores.where((store) {
        final storeName = (store['name'] ?? '').toString().toLowerCase();
        final storeCat = (store['category'] ?? '').toString().toLowerCase();
        final storeDesc = (store['description'] ?? '').toString().toLowerCase();
        final storeTag = (store['tagline'] ?? '').toString().toLowerCase();
        final subcats = (store['subcategories'] as List<dynamic>?)
                ?.map((e) => e.toString().toLowerCase())
                .join(' ') ??
            '';
        return storeName.contains(_searchQuery) ||
            storeCat.contains(_searchQuery) ||
            storeDesc.contains(_searchQuery) ||
            storeTag.contains(_searchQuery) ||
            subcats.contains(_searchQuery);
      }).toList();
    }

    // 2. Filtrado por categoría seleccionada
    final categoryFiltered = searchFiltered.where((store) {
      if (_selectedCategory == 'Todos') return true;
      final storeCat = (store['category'] ?? '').toString().toLowerCase();
      final storeName = (store['name'] ?? '').toString().toLowerCase();
      final target = _selectedCategory.toLowerCase();
      if (target == 'comida' || target == 'restaurantes') {
        return storeCat.contains('hamburguesa') ||
            storeCat.contains('sushi') ||
            storeCat.contains('pizza') ||
            storeCat.contains('comida') ||
            storeCat.contains('grill') ||
            storeCat.contains('restauran');
      }
      if (target == 'farmacias') {
        return storeCat.contains('farma') ||
            storeCat.contains('salud') ||
            storeName.contains('farma');
      }
      if (target == 'markets' || target == 'súper') {
        return storeCat.contains('market') ||
            storeCat.contains('super') ||
            storeName.contains('market');
      }
      if (target == 'repuestos') {
        return storeCat.contains('repuesto') ||
            storeCat.contains('moto') ||
            storeCat.contains('auto');
      }
      if (target == 'juguetes') {
        return storeCat.contains('juguete') ||
            storeCat.contains('regalo') ||
            storeCat.contains('niño');
      }
      if (target == 'tecnología') {
        return storeCat.contains('tecno') ||
            storeCat.contains('comput') ||
            storeCat.contains('celul');
      }
      if (target == 'mascotas') {
        return storeCat.contains('mascota') || storeCat.contains('veterin');
      }
      if (target == 'licores') {
        return storeCat.contains('licor') ||
            storeCat.contains('vino') ||
            storeCat.contains('cerveza') ||
            storeCat.contains('bodega');
      }
      if (target == 'postres') {
        return storeCat.contains('postre') ||
            storeCat.contains('dulce') ||
            storeCat.contains('helado') ||
            storeCat.contains('panad');
      }
      return storeCat.contains(target) || storeName.contains(target);
    }).toList();

    // 2. Filtro preferente de cobertura por sucursales
    final inRange = categoryFiltered.where((store) {
      final branches = store['branches'] as List<dynamic>? ?? [];
      if (branches.isNotEmpty) {
        for (final b in branches) {
          final bLat =
              b is Branch ? b.latitude : (b['latitude'] as num?)?.toDouble();
          final bLng =
              b is Branch ? b.longitude : (b['longitude'] as num?)?.toDouble();
          final bRadius = b is Branch
              ? b.deliveryRadiusKm
              : ((b['delivery_radius_km'] ?? b['deliveryRadiusKm']) as num?)
                      ?.toDouble() ??
                  15.0;
          if (bLat != null && bLng != null && bLat != 0 && bLng != 0) {
            final d = ApiService.calculateDistanceKm(
                bLat, bLng, selectedAddr.latitude, selectedAddr.longitude);
            if (d <= bRadius) return true;
          }
        }
      }
      final storeLat = (store['lat'] as num?)?.toDouble() ??
          (store['latitude'] as num?)?.toDouble();
      final storeLng = (store['lng'] as num?)?.toDouble() ??
          (store['longitude'] as num?)?.toDouble();
      final maxRadius = (store['delivery_radius_km'] as num?)?.toDouble() ??
          (store['deliveryRadiusKm'] as num?)?.toDouble() ??
          15.0;
      if (storeLat != null &&
          storeLng != null &&
          storeLat != 0 &&
          storeLng != 0) {
        final dist = ApiService.calculateDistanceKm(
            storeLat, storeLng, selectedAddr.latitude, selectedAddr.longitude);
        return dist <= maxRadius;
      }
      return true;
    }).toList();

    // Si hay comercios dentro del radio de entrega, mostrarlos.
    // Si la ubicación seleccionada está temporalmente fuera de radio, permitir explorar los comercios
    // disponibles para que el cliente nunca vea la pantalla vacía.
    return inRange.isNotEmpty ? inRange : categoryFiltered;
  }

  Future<void> _openStore(Map<String, dynamic> store) async {
    final rawBranches = store['branches'];
    List<Branch> branches = [];
    if (rawBranches is List) {
      branches = rawBranches
          .map((b) =>
              b is Branch ? b : Branch.fromJson(b as Map<String, dynamic>))
          .toList();
    }
    if (branches.isEmpty) {
      final fetched = await ApiService()
          .fetchBranchesForCompany(store['id']?.toString() ?? '');
      if (fetched.isNotEmpty) branches = fetched;
    }
    branches = branches.where((b) => b.status == 'active').toList();

    if (!mounted) return;

    if (branches.length > 1) {
      final userAddr = CartService().selectedAddress;
      final selected = await BranchSelectorBottomSheet.show(
        context: context,
        companyName: store['name'] ?? 'Comercio',
        branches: branches,
        userLat: userAddr.latitude,
        userLng: userAddr.longitude,
      );
      if (selected != null && mounted) {
        Navigator.push(
          context,
          MaterialPageRoute(
            builder: (_) => StoreDetailScreen(
              storeData: store,
              sessionService: widget.sessionService,
              initialBranch: selected,
            ),
          ),
        );
      }
    } else {
      Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => StoreDetailScreen(
            storeData: store,
            sessionService: widget.sessionService,
            initialBranch: branches.isNotEmpty ? branches.first : null,
          ),
        ),
      );
    }
  }

  Widget _buildFeaturedStoreCard(Map<String, dynamic> store, bool isDark) {
    final isOpen = _isStoreOpenNow(store);
    return InkWell(
      borderRadius: BorderRadius.circular(16),
      onTap: () => _openStore(store),
      child: Container(
        width: 220,
        decoration: BoxDecoration(
          color: isDark ? AppTheme.darkSurface : Colors.white,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
              color: isDark ? AppTheme.darkBorder : AppTheme.lightBorder),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withOpacity(isDark ? 0.2 : 0.04),
              blurRadius: 8,
              offset: const Offset(0, 3),
            ),
          ],
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Stack(
              children: [
                _buildAdaptiveImage(
                  store['imageUrl'],
                  height: 95,
                  width: double.infinity,
                  fit: BoxFit.cover,
                  borderRadius:
                      const BorderRadius.vertical(top: Radius.circular(15)),
                ),
                Positioned(
                  top: 8,
                  left: 8,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 6, vertical: 2.5),
                    decoration: BoxDecoration(
                      color: const Color(0xFFF59E0B),
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: Text(
                      'TOP SELECCIÓN',
                      style: GoogleFonts.outfit(
                          fontSize: 8.5,
                          fontWeight: FontWeight.w900,
                          color: Colors.white),
                    ),
                  ),
                ),
                Positioned(
                  top: 8,
                  right: 8,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 6, vertical: 2.5),
                    decoration: BoxDecoration(
                      color: isOpen
                          ? const Color(0xFF10B981)
                          : const Color(0xFFEF4444),
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: Text(
                      isOpen ? 'Abierto' : 'Cerrado',
                      style: GoogleFonts.outfit(
                          fontSize: 8.5,
                          fontWeight: FontWeight.w800,
                          color: Colors.white),
                    ),
                  ),
                ),
              ],
            ),
            Padding(
              padding: const EdgeInsets.all(10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    store['name'] ?? 'Comercio',
                    style: GoogleFonts.outfit(
                        fontSize: 13, fontWeight: FontWeight.w700),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  const SizedBox(height: 3),
                  Row(
                    children: [
                      const Icon(Icons.star_rounded,
                          size: 14, color: AppTheme.amberAccent),
                      const SizedBox(width: 3),
                      Text(
                        store['rating']?.toString() ?? '4.9',
                        style: GoogleFonts.outfit(
                            fontSize: 11, fontWeight: FontWeight.w700),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        store['category'] ?? 'Restaurante',
                        style: GoogleFonts.outfit(
                            fontSize: 10.5,
                            color: isDark
                                ? const Color(0xFF94A3B8)
                                : const Color(0xFF64748B)),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildStoreGridCard(Map<String, dynamic> store, bool isDark) {
    final isOpen = _isStoreOpenNow(store);
    final isFav = widget.sessionService.isFavorite(
      store['id']?.toString() ?? '',
      slug: store['slug']?.toString(),
    );
    final selectedAddr = CartService().selectedAddress;
    final sLat = (store['lat'] as num?)?.toDouble() ??
        (store['latitude'] as num?)?.toDouble();
    final sLng = (store['lng'] as num?)?.toDouble() ??
        (store['longitude'] as num?)?.toDouble();
    final storeDist = (sLat != null && sLng != null && sLat != 0 && sLng != 0)
        ? ApiService.calculateDistanceKm(
            sLat, sLng, selectedAddr.latitude, selectedAddr.longitude)
        : null;

    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      decoration: BoxDecoration(
        color: isDark ? AppTheme.darkSurface : Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
            color: isDark ? AppTheme.darkBorder : AppTheme.lightBorder),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(isDark ? 0.2 : 0.04),
            blurRadius: 8,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: () => _openStore(store),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Stack(
                children: [
                  _buildAdaptiveImage(
                    store['imageUrl'],
                    height: 120,
                    width: double.infinity,
                    fit: BoxFit.cover,
                    borderRadius:
                        const BorderRadius.vertical(top: Radius.circular(15)),
                  ),
                  Positioned(
                    top: 8,
                    left: 8,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 7, vertical: 3),
                      decoration: BoxDecoration(
                        color: isOpen
                            ? const Color(0xFF10B981)
                            : const Color(0xFFEF4444),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Text(
                        isOpen ? '🟢 Abierto' : '🔴 Cerrado',
                        style: GoogleFonts.outfit(
                            fontSize: 10,
                            fontWeight: FontWeight.w800,
                            color: Colors.white),
                      ),
                    ),
                  ),
                  if (AgeRestrictionHelper.isStoreAgeRestricted(store))
                    Positioned(
                      bottom: 8,
                      right: 8,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 7, vertical: 3),
                        decoration: BoxDecoration(
                          color: const Color(0xFFE11D48),
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Text(
                          '🔞 +18',
                          style: GoogleFonts.outfit(
                              fontSize: 10,
                              fontWeight: FontWeight.w900,
                              color: Colors.white),
                        ),
                      ),
                    ),
                  Positioned(
                    top: 8,
                    right: 8,
                    child: Container(
                      decoration: const BoxDecoration(
                        color: Color(0x99000000),
                        shape: BoxShape.circle,
                      ),
                      child: IconButton(
                        constraints:
                            const BoxConstraints(minWidth: 32, minHeight: 32),
                        padding: EdgeInsets.zero,
                        icon: Icon(
                          isFav
                              ? Icons.favorite_rounded
                              : Icons.favorite_border_rounded,
                          color: isFav ? const Color(0xFFEF4444) : Colors.white,
                          size: 18,
                        ),
                        onPressed: () async {
                          await widget.sessionService.toggleFavorite(
                            store['id']?.toString() ?? '',
                            slug: store['slug']?.toString(),
                          );
                          if (mounted) setState(() {});
                        },
                      ),
                    ),
                  ),
                ],
              ),
              Padding(
                padding: const EdgeInsets.all(12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      store['name'] ?? 'Comercio',
                      style: GoogleFonts.outfit(
                          fontSize: 15, fontWeight: FontWeight.w700),
                    ),
                    const SizedBox(height: 3),
                    Row(
                      children: [
                        const Icon(Icons.star_rounded,
                            size: 14, color: AppTheme.amberAccent),
                        const SizedBox(width: 3),
                        Text(
                          store['rating']?.toString() ?? '4.8',
                          style: GoogleFonts.outfit(
                              fontSize: 12, fontWeight: FontWeight.w700),
                        ),
                        const SizedBox(width: 10),
                        Text(
                          store['category'] ?? 'Restaurante',
                          style: GoogleFonts.outfit(
                              fontSize: 11.5,
                              color: isDark
                                  ? const Color(0xFF94A3B8)
                                  : const Color(0xFF64748B)),
                        ),
                        if (storeDist != null) ...[
                          const Spacer(),
                          Text(
                            '${storeDist.toStringAsFixed(1)} km',
                            style: GoogleFonts.outfit(
                                fontSize: 11.5,
                                color: isDark
                                    ? const Color(0xFF94A3B8)
                                    : const Color(0xFF64748B)),
                          ),
                        ],
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildStoreListCard(Map<String, dynamic> store, bool isDark) {
    final isOpen = _isStoreOpenNow(store);
    final isFav = widget.sessionService.isFavorite(
      store['id']?.toString() ?? '',
      slug: store['slug']?.toString(),
    );
    final selectedAddr = CartService().selectedAddress;
    final sLat = (store['lat'] as num?)?.toDouble() ??
        (store['latitude'] as num?)?.toDouble();
    final sLng = (store['lng'] as num?)?.toDouble() ??
        (store['longitude'] as num?)?.toDouble();
    final storeDist = (sLat != null && sLng != null && sLat != 0 && sLng != 0)
        ? ApiService.calculateDistanceKm(
            sLat, sLng, selectedAddr.latitude, selectedAddr.longitude)
        : null;

    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      decoration: BoxDecoration(
        color: isDark ? AppTheme.darkSurface : Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
            color: isDark ? AppTheme.darkBorder : AppTheme.lightBorder),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(isDark ? 0.2 : 0.04),
            blurRadius: 8,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: () => _openStore(store),
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Row(
              children: [
                _buildAdaptiveImage(
                  store['imageUrl'],
                  width: 72,
                  height: 72,
                  fit: BoxFit.cover,
                  borderRadius: BorderRadius.circular(12),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Expanded(
                            child: Row(
                              children: [
                                Flexible(
                                  child: Text(
                                    store['name'] ?? 'Comercio',
                                    style: GoogleFonts.outfit(
                                        fontSize: 15, fontWeight: FontWeight.w700),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                                if (AgeRestrictionHelper.isStoreAgeRestricted(store)) ...[
                                  const SizedBox(width: 6),
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 5, vertical: 1.5),
                                    decoration: BoxDecoration(
                                      color: const Color(0xFFE11D48),
                                      borderRadius: BorderRadius.circular(5),
                                    ),
                                    child: Text(
                                      '+18',
                                      style: GoogleFonts.outfit(
                                          fontSize: 9,
                                          fontWeight: FontWeight.w900,
                                          color: Colors.white),
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ),
                          Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 6, vertical: 2),
                            decoration: BoxDecoration(
                              color: isOpen
                                  ? const Color(0xFF10B981).withOpacity(0.12)
                                  : const Color(0xFFEF4444).withOpacity(0.12),
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: Text(
                              isOpen ? 'Abierto' : 'Cerrado',
                              style: GoogleFonts.outfit(
                                fontSize: 9.5,
                                fontWeight: FontWeight.w800,
                                color: isOpen
                                    ? const Color(0xFF10B981)
                                    : const Color(0xFFEF4444),
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 3),
                      Text(
                        store['category'] ?? 'Restaurante',
                        style: GoogleFonts.outfit(
                            fontSize: 11.5,
                            color: isDark
                                ? const Color(0xFF94A3B8)
                                : const Color(0xFF64748B)),
                      ),
                      const SizedBox(height: 6),
                      Row(
                        children: [
                          const Icon(Icons.star_rounded,
                              size: 14, color: AppTheme.amberAccent),
                          const SizedBox(width: 3),
                          Text(
                            store['rating']?.toString() ?? '4.8',
                            style: GoogleFonts.outfit(
                                fontSize: 11.5, fontWeight: FontWeight.w700),
                          ),
                          if (storeDist != null) ...[
                            const SizedBox(width: 10),
                            const Icon(Icons.navigation_rounded,
                                size: 12, color: Colors.grey),
                            const SizedBox(width: 2),
                            Text(
                              '${storeDist.toStringAsFixed(1)} km',
                              style: GoogleFonts.outfit(
                                  fontSize: 11, color: Colors.grey),
                            ),
                          ],
                        ],
                      ),
                    ],
                  ),
                ),
                IconButton(
                  icon: Icon(
                    isFav
                        ? Icons.favorite_rounded
                        : Icons.favorite_border_rounded,
                    color: isFav
                        ? const Color(0xFFEF4444)
                        : (isDark ? Colors.white38 : Colors.grey.shade400),
                    size: 20,
                  ),
                  onPressed: () async {
                    await widget.sessionService.toggleFavorite(
                      store['id']?.toString() ?? '',
                      slug: store['slug']?.toString(),
                    );
                    if (mounted) setState(() {});
                  },
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildStoreSkeletons(bool isDark) {
    return Column(
      children: List.generate(3, (idx) {
        return Container(
          margin: const EdgeInsets.only(bottom: 14),
          height: 180,
          decoration: BoxDecoration(
            color: isDark ? AppTheme.darkSurface : const Color(0xFFF1F5F9),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
                color: isDark ? AppTheme.darkBorder : AppTheme.lightBorder),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                height: 110,
                decoration: BoxDecoration(
                  color: isDark ? Colors.white10 : const Color(0xFFE2E8F0),
                  borderRadius:
                      const BorderRadius.vertical(top: Radius.circular(15)),
                ),
              ),
              Padding(
                padding: const EdgeInsets.all(12),
                child: Row(
                  children: [
                    Container(
                      width: 120,
                      height: 14,
                      decoration: BoxDecoration(
                        color:
                            isDark ? Colors.white10 : const Color(0xFFE2E8F0),
                        borderRadius: BorderRadius.circular(4),
                      ),
                    ),
                    const Spacer(),
                    Container(
                      width: 40,
                      height: 14,
                      decoration: BoxDecoration(
                        color:
                            isDark ? Colors.white10 : const Color(0xFFE2E8F0),
                        borderRadius: BorderRadius.circular(4),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        );
      }),
    );
  }
}
