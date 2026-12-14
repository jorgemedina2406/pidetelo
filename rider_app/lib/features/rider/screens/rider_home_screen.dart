import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:image_picker/image_picker.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../../core/models/order_model.dart';
import '../../../core/models/user_model.dart';
import '../../../core/services/dolar_api_service.dart';
import '../../../core/services/rider_service.dart';
import '../../../core/services/rider_location_service.dart';
import '../../../core/services/notification_service.dart';
import '../../../core/services/session_service.dart';
import '../../../core/theme/app_theme.dart';
import '../../auth/screens/rider_login_screen.dart';
import 'rider_navigation_screen.dart';

class RiderHomeScreen extends StatefulWidget {
  final SessionService sessionService;

  const RiderHomeScreen({super.key, required this.sessionService});

  @override
  State<RiderHomeScreen> createState() => _RiderHomeScreenState();
}

class _RiderHomeScreenState extends State<RiderHomeScreen> {
  int _selectedTab = 0;
  final RiderService _riderService = RiderService();
  final DolarApiService _dolarApi = DolarApiService();
  final RiderLocationService _locationService = RiderLocationService();

  @override
  void initState() {
    super.initState();
    final riderId = widget.sessionService.currentRider?.id;
    _riderService.init(riderId);
    _dolarApi.init();
    if (riderId != null && riderId.isNotEmpty) {
      NotificationService().init(riderId: riderId);
      _locationService.addListener(_onLocationUpdate);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _initLocationTrackingWithDisclosure(riderId);
      });
    }
  }

  Future<void> _initLocationTrackingWithDisclosure(String riderId) async {
    try {
      final perm = await Geolocator.checkPermission();
      if (perm == LocationPermission.always || perm == LocationPermission.whileInUse) {
        await _locationService.startTracking(riderId);
        return;
      }

      if (perm == LocationPermission.denied && mounted) {
        final accepted = await showDialog<bool>(
          context: context,
          barrierDismissible: false,
          builder: (ctx) => AlertDialog(
            backgroundColor: const Color(0xFF0F172A),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
            title: Row(
              children: [
                const Icon(Icons.location_on_rounded, color: AppTheme.primary),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Permiso de Ubicación GPS',
                    style: GoogleFonts.outfit(
                      fontSize: 17,
                      fontWeight: FontWeight.w800,
                      color: Colors.white,
                    ),
                  ),
                ),
              ],
            ),
            content: Text(
              'Pídetelo Repartidor recopila tu ubicación GPS en tiempo real mediante una notificación activa para asignarte pedidos cercanos y mostrar tu ruta al comercio y al cliente mientras realizas entregas, incluso cuando apagas la pantalla o usas otra aplicación de mapas.',
              style: GoogleFonts.outfit(
                fontSize: 13.5,
                height: 1.45,
                color: const Color(0xFFCBD5E1),
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(ctx).pop(false),
                child: Text(
                  'Ahora no',
                  style: GoogleFonts.outfit(color: Colors.white54, fontWeight: FontWeight.w600),
                ),
              ),
              ElevatedButton(
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppTheme.primary,
                  foregroundColor: Colors.white,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                ),
                onPressed: () => Navigator.of(ctx).pop(true),
                child: Text(
                  'Continuar y activar GPS',
                  style: GoogleFonts.outfit(fontWeight: FontWeight.w700),
                ),
              ),
            ],
          ),
        );

        if (accepted != true || !mounted) {
          return;
        }
      }
    } catch (_) {}

    await _locationService.startTracking(riderId);
  }

  @override
  void dispose() {
    _locationService.removeListener(_onLocationUpdate);
    super.dispose();
  }

  void _onLocationUpdate() {
    if (mounted) setState(() {});
  }

  // --- MODAL: AGREGAR CUENTA DE RETIRO (VALIDANDO PERFIL) ---
  void _showAddAccountModal(BuildContext context, RiderUser rider) {
    final typeCtrl = ValueNotifier<String>('pago_movil');
    final bankCtrl = TextEditingController(text: '0102 - Banco de Venezuela');
    final accountCtrl = TextEditingController(); // Phone or Account
    final idCtrl = TextEditingController(text: rider.nationalId ?? '');
    final nameCtrl = TextEditingController(text: rider.name);
    final phoneCtrl = TextEditingController(text: rider.phone);

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: const Color(0xFF0F172A),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setMState) {
          return Padding(
            padding: EdgeInsets.only(
              left: 24,
              right: 24,
              top: 24,
              bottom: MediaQuery.of(ctx).viewInsets.bottom + 24,
            ),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Center(
                    child: Container(
                      width: 44,
                      height: 4,
                      decoration: BoxDecoration(
                        color: Colors.white24,
                        borderRadius: BorderRadius.circular(10),
                      ),
                    ),
                  ),
                  const SizedBox(height: 18),
                  Text(
                    'Registrar Método de Retiro',
                    style: GoogleFonts.outfit(
                      fontSize: 20,
                      fontWeight: FontWeight.w800,
                      color: Colors.white,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'Por seguridad, la cuenta debe ser personal y coincidir exactamente con los datos de tu perfil de repartidor.',
                    style: GoogleFonts.outfit(
                      fontSize: 12,
                      color: const Color(0xFF94A3B8),
                    ),
                  ),
                  const SizedBox(height: 16),

                  // Account Type Selector
                  Row(
                    children: [
                      _buildMethodChip('Pago Móvil', typeCtrl.value == 'pago_movil', () {
                        setMState(() => typeCtrl.value = 'pago_movil');
                      }),
                      const SizedBox(width: 8),
                      _buildMethodChip('Transferencia', typeCtrl.value == 'bank_transfer', () {
                        setMState(() => typeCtrl.value = 'bank_transfer');
                      }),
                      const SizedBox(width: 8),
                      _buildMethodChip('Zelle', typeCtrl.value == 'zelle', () {
                        setMState(() => typeCtrl.value = 'zelle');
                      }),
                    ],
                  ),
                  const SizedBox(height: 16),

                  // Bank / Platform Name
                  Text('Banco / Entidad', style: GoogleFonts.outfit(fontSize: 12, color: Colors.white70)),
                  const SizedBox(height: 6),
                  TextField(
                    controller: bankCtrl,
                    style: GoogleFonts.outfit(color: Colors.white),
                    decoration: const InputDecoration(hintText: 'Ej: 0102 - Banco de Venezuela, Banesco, Mercantil'),
                  ),
                  const SizedBox(height: 12),

                  // Account Number / Identifier
                  Text(
                    typeCtrl.value == 'pago_movil'
                        ? 'Número de Teléfono Pago Móvil'
                        : typeCtrl.value == 'zelle'
                            ? 'Correo o Teléfono Zelle'
                            : 'Número de Cuenta (20 dígitos)',
                    style: GoogleFonts.outfit(fontSize: 12, color: Colors.white70),
                  ),
                  const SizedBox(height: 6),
                  TextField(
                    controller: accountCtrl,
                    style: GoogleFonts.outfit(color: Colors.white),
                    decoration: InputDecoration(
                      hintText: typeCtrl.value == 'pago_movil'
                          ? '04121234567'
                          : typeCtrl.value == 'zelle'
                              ? 'rider@ejemplo.com'
                              : '01020000000000000000',
                    ),
                  ),
                  const SizedBox(height: 12),

                  // Titular Name (Verified against profile)
                  Text('Nombre del Titular (Debe ser tuyo)', style: GoogleFonts.outfit(fontSize: 12, color: Colors.white70)),
                  const SizedBox(height: 6),
                  TextField(
                    controller: nameCtrl,
                    style: GoogleFonts.outfit(color: Colors.white),
                    decoration: InputDecoration(
                      hintText: rider.name,
                      helperText: 'Debe coincidir con: ${rider.name}',
                      helperStyle: const TextStyle(color: Color(0xFF65A30D)),
                    ),
                  ),
                  const SizedBox(height: 12),

                  // National ID (Cédula)
                  Text('Cédula de Identidad', style: GoogleFonts.outfit(fontSize: 12, color: Colors.white70)),
                  const SizedBox(height: 6),
                  TextField(
                    controller: idCtrl,
                    style: GoogleFonts.outfit(color: Colors.white),
                    decoration: InputDecoration(
                      hintText: rider.nationalId ?? 'V-12345678',
                      helperText: 'Debe coincidir con: ${rider.nationalId ?? "Tu cédula"}',
                      helperStyle: const TextStyle(color: Color(0xFF65A30D)),
                    ),
                  ),
                  const SizedBox(height: 22),

                  // Save Button
                  ElevatedButton(
                    onPressed: () async {
                      final enteredBank = bankCtrl.text.trim();
                      final enteredAcc = accountCtrl.text.trim();
                      final enteredName = nameCtrl.text.trim();
                      final enteredId = idCtrl.text.trim();

                      if (enteredBank.isEmpty || enteredAcc.isEmpty || enteredName.isEmpty || enteredId.isEmpty) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(content: Text('Por favor completa todos los campos requeridos.')),
                        );
                        return;
                      }

                      // STRICT PROFILE VALIDATION (Item 5 requirement)
                      final profileNameNormalized = rider.name.toLowerCase().replaceAll(RegExp(r'\s+'), '');
                      final enteredNameNormalized = enteredName.toLowerCase().replaceAll(RegExp(r'\s+'), '');

                      final profileIdNormalized = (rider.nationalId ?? '').toUpperCase().replaceAll(RegExp(r'[^0-9A-Z]'), '');
                      final enteredIdNormalized = enteredId.toUpperCase().replaceAll(RegExp(r'[^0-9A-Z]'), '');

                      if (profileIdNormalized.isNotEmpty && profileIdNormalized != enteredIdNormalized) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            content: Text(
                              'Validación fallida: La cédula ($enteredId) no coincide con la de tu perfil (${rider.nationalId}). Por seguridad solo puedes retirar a tus propias cuentas.',
                            ),
                            backgroundColor: Colors.redAccent,
                          ),
                        );
                        return;
                      }

                      // Check name match approximately (at least first name or last name contained)
                      if (!profileNameNormalized.contains(enteredNameNormalized) &&
                          !enteredNameNormalized.contains(profileNameNormalized)) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            content: Text(
                              'Validación fallida: El titular ($enteredName) no coincide con tu nombre registrado (${rider.name}).',
                            ),
                            backgroundColor: Colors.redAccent,
                          ),
                        );
                        return;
                      }

                      final newAccount = RiderPaymentAccount(
                        id: 'acc_${DateTime.now().millisecondsSinceEpoch}',
                        type: typeCtrl.value,
                        bank: enteredBank,
                        accountNumber: enteredAcc,
                        holderName: enteredName,
                        nationalId: enteredId,
                        phone: phoneCtrl.text.trim(),
                        isDefault: rider.paymentAccounts.isEmpty,
                      );

                      await widget.sessionService.addPaymentAccount(newAccount);

                      if (!ctx.mounted) return;
                      Navigator.pop(ctx);

                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(
                          content: Text('Método de retiro verificado y agregado exitosamente.'),
                          backgroundColor: Color(0xFF10B981),
                        ),
                      );
                    },
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppTheme.primary,
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(vertical: 14),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                    ),
                    child: Text(
                      'Verificar y Guardar Cuenta',
                      style: GoogleFonts.outfit(fontSize: 15, fontWeight: FontWeight.w800),
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  // --- MODAL: SOLICITAR RETIRO ---
  void _showWithdrawalModal(BuildContext context, [MerchantEarningSummary? preselectedMerchant]) {
    final rider = widget.sessionService.currentRider;
    if (rider == null) return;

    if (rider.paymentAccounts.isEmpty) {
      _showAddAccountModal(context, rider);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Primero registra un método de retiro verificado a tu nombre.')),
      );
      return;
    }

    // Filtrar comercios donde realmente se pueda retirar a libre demanda
    final merchantList = _riderService.merchantBalances
        .where((m) => m.isOnDemand && m.availableBalance > 0)
        .toList();

    // Si el comercio preseleccionado no es ON_DEMAND, no permitir retiro manual
    if (preselectedMerchant != null && !preselectedMerchant.isOnDemand) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            '${preselectedMerchant.merchantName} liquida por corte programado (${preselectedMerchant.scheduleDescription}). Los pagos se realizan automáticamente a tu cuenta.',
          ),
          backgroundColor: const Color(0xFF0F172A),
          duration: const Duration(seconds: 4),
        ),
      );
      return;
    }

    if (merchantList.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Tus comercios asociados operan con liquidación programada automática. No requieres solicitar retiro manual.',
          ),
          backgroundColor: const Color(0xFF0F172A),
          duration: const Duration(seconds: 4),
        ),
      );
      return;
    }

    MerchantEarningSummary? selectedMerchant = preselectedMerchant;
    if (selectedMerchant == null || !selectedMerchant.isOnDemand) {
      selectedMerchant = merchantList.first;
    }

    final amountCtrl = TextEditingController();
    RiderPaymentAccount selectedAcc = rider.paymentAccounts.first;

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: const Color(0xFF0F172A),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) {
          final maxBalance = selectedMerchant != null
              ? selectedMerchant!.availableBalance
              : _riderService.availableBalance;

          return Padding(
            padding: EdgeInsets.only(
              left: 24,
              right: 24,
              top: 24,
              bottom: MediaQuery.of(ctx).viewInsets.bottom + 24,
            ),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Center(
                    child: Container(
                      width: 44,
                      height: 4,
                      decoration: BoxDecoration(
                        color: Colors.white24,
                        borderRadius: BorderRadius.circular(10),
                      ),
                    ),
                  ),
                  const SizedBox(height: 18),
                  Text(
                    'Solicitar Retiro de Ganancias',
                    style: GoogleFonts.outfit(
                      fontSize: 20,
                      fontWeight: FontWeight.w800,
                      color: Colors.white,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Selecciona el comercio y tu cuenta para recibir la liquidación vía Pago Móvil.',
                    style: GoogleFonts.outfit(fontSize: 12, color: const Color(0xFF94A3B8)),
                  ),
                  const SizedBox(height: 14),

                  // Selector de Comercio al que se le solicita
                  if (merchantList.isNotEmpty) ...[
                    Text('Comercio deudor', style: GoogleFonts.outfit(fontSize: 12, color: Colors.white70, fontWeight: FontWeight.w600)),
                    const SizedBox(height: 6),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 14),
                      decoration: BoxDecoration(
                        color: const Color(0xFF1E293B),
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: Colors.white12),
                      ),
                      child: DropdownButtonHideUnderline(
                        child: DropdownButton<MerchantEarningSummary>(
                          value: selectedMerchant,
                          isExpanded: true,
                          dropdownColor: const Color(0xFF1E293B),
                          items: merchantList.map((m) {
                            return DropdownMenuItem(
                              value: m,
                              child: Row(
                                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                children: [
                                  Expanded(
                                    child: Text(
                                      m.merchantName,
                                      style: GoogleFonts.outfit(fontSize: 13, color: Colors.white, fontWeight: FontWeight.bold),
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                                  Text(
                                    '\$${m.availableBalance.toStringAsFixed(2)}',
                                    style: GoogleFonts.outfit(fontSize: 12, color: AppTheme.primary, fontWeight: FontWeight.bold),
                                  ),
                                ],
                              ),
                            );
                          }).toList(),
                          onChanged: (m) {
                            if (m != null) {
                              setModalState(() {
                                selectedMerchant = m;
                                amountCtrl.text = '';
                              });
                            }
                          },
                        ),
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      'Saldo disponible en este local: ${_dolarApi.formatUsdWithBs(maxBalance)}',
                      style: GoogleFonts.outfit(
                        fontSize: 12,
                        color: AppTheme.primary,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 14),
                  ] else ...[
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: const Color(0xFF1E293B),
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: Colors.white12),
                      ),
                      child: Row(
                        children: [
                          const Icon(Icons.storefront_outlined,
                              color: Color(0xFF94A3B8), size: 20),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              'Aún no posees entregas completadas ni saldo disponible por liquidar en comercios.',
                              style: GoogleFonts.outfit(
                                  fontSize: 12,
                                  color: const Color(0xFF94A3B8)),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 14),
                  ],

                  // Account Selector
                  Text('Cuenta Destino (Verificada)', style: GoogleFonts.outfit(fontSize: 12, color: Colors.white70, fontWeight: FontWeight.w600)),
                  const SizedBox(height: 6),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 14),
                    decoration: BoxDecoration(
                      color: const Color(0xFF1E293B),
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: Colors.white12),
                    ),
                    child: DropdownButtonHideUnderline(
                      child: DropdownButton<RiderPaymentAccount>(
                        value: selectedAcc,
                        isExpanded: true,
                        dropdownColor: const Color(0xFF1E293B),
                        items: rider.paymentAccounts.map((acc) {
                          return DropdownMenuItem(
                            value: acc,
                            child: Text(
                              '${acc.type.toUpperCase()}: ${acc.bank} - ${acc.accountNumber}',
                              style: GoogleFonts.outfit(fontSize: 13, color: Colors.white),
                            ),
                          );
                        }).toList(),
                        onChanged: (acc) {
                          if (acc != null) setModalState(() => selectedAcc = acc);
                        },
                      ),
                    ),
                  ),
                  const SizedBox(height: 14),

                  // Amount input
                  Text('Monto a Retirar (\$ USD)', style: GoogleFonts.outfit(fontSize: 12, color: Colors.white70, fontWeight: FontWeight.w600)),
                  const SizedBox(height: 6),
                  TextField(
                    controller: amountCtrl,
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    style: GoogleFonts.outfit(color: Colors.white, fontWeight: FontWeight.w700),
                    onChanged: (v) => setModalState(() {}),
                    decoration: InputDecoration(
                      hintText: '0.00',
                      prefixText: '\$ ',
                      prefixStyle: GoogleFonts.outfit(color: AppTheme.primary, fontWeight: FontWeight.w700),
                      suffixIcon: TextButton(
                        onPressed: () {
                          amountCtrl.text = maxBalance.toStringAsFixed(2);
                          setModalState(() {});
                        },
                        child: Text(
                          'TODO',
                          style: GoogleFonts.outfit(
                            color: AppTheme.primary,
                            fontWeight: FontWeight.w800,
                            fontSize: 12,
                          ),
                        ),
                      ),
                    ),
                  ),
                  if ((double.tryParse(amountCtrl.text) ?? 0) > 0) ...[
                    const SizedBox(height: 6),
                    Text(
                      'Equivalente oficial: ${_dolarApi.formatUsdWithBs(double.tryParse(amountCtrl.text) ?? 0)}',
                      style: GoogleFonts.outfit(fontSize: 12, color: const Color(0xFF65A30D), fontWeight: FontWeight.w700),
                    ),
                  ],
                  const SizedBox(height: 22),

                  ElevatedButton(
                    onPressed: () async {
                      final enteredAmount = double.tryParse(amountCtrl.text.trim()) ?? 0.0;

                      if (enteredAmount <= 0) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(content: Text('Ingresa un monto válido para retirar.')),
                        );
                        return;
                      }

                      if (selectedMerchant != null && !selectedMerchant!.isOnDemand) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(content: Text('${selectedMerchant!.merchantName} liquida por corte programado (${selectedMerchant!.scheduleDescription}).')),
                        );
                        return;
                      }

                      if (selectedMerchant != null && enteredAmount < selectedMerchant!.minWithdrawalAmount) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(content: Text('El monto mínimo de retiro para este comercio es de \$${selectedMerchant!.minWithdrawalAmount.toStringAsFixed(2)}.')),
                        );
                        return;
                      }

                      final destDetails = '${selectedAcc.bank} • ${selectedAcc.accountNumber} • ${selectedAcc.nationalId}';
                      final targetTenantId = selectedMerchant?.tenantId ?? 'general';
                      final targetMerchantName = selectedMerchant?.merchantName ?? 'Comercio Pídetelo';

                      final success = await _riderService.requestPayout(
                        amount: enteredAmount,
                        method: selectedAcc.type,
                        destinationDetails: destDetails,
                        tenantId: targetTenantId,
                        merchantName: targetMerchantName,
                        account: selectedAcc,
                        rider: rider,
                      );

                      if (!ctx.mounted) return;
                      Navigator.of(ctx).pop();

                      if (success && mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            content: Text('Retiro de ${_dolarApi.formatUsdWithBs(enteredAmount)} solicitado a $targetMerchantName exitosamente.'),
                            backgroundColor: AppTheme.primary,
                          ),
                        );
                      }
                    },
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppTheme.primary,
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(vertical: 16),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                    ),
                    child: Text(
                      'Confirmar y Notificar al Comercio',
                      style: GoogleFonts.outfit(fontSize: 15, fontWeight: FontWeight.w800),
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  ImageProvider? _getAvatarProvider(String? url) {
    if (url == null || url.trim().isEmpty) return null;
    final trimmed = url.trim();
    if (trimmed.startsWith('data:image')) {
      try {
        final commaIdx = trimmed.indexOf(',');
        final base64Data = commaIdx != -1 ? trimmed.substring(commaIdx + 1) : trimmed;
        return MemoryImage(base64Decode(base64Data));
      } catch (_) {
        return null;
      }
    }
    return NetworkImage(trimmed);
  }

  Future<void> _pickAvatarFromDevice(BuildContext ctx, ImageSource source, RiderUser rider) async {
    try {
      final picker = ImagePicker();
      final picked = await picker.pickImage(
        source: source,
        maxWidth: 720,
        maxHeight: 720,
        imageQuality: 85,
      );
      if (picked == null) return;

      final bytes = await picked.readAsBytes();
      final base64Img = 'data:image/jpeg;base64,${base64Encode(bytes)}';

      String finalUrl = base64Img;
      try {
        final supabase = Supabase.instance.client;
        final filename = 'rider_${rider.id}_${DateTime.now().millisecondsSinceEpoch}.jpg';
        await supabase.storage.from('avatars').uploadBinary(
          filename,
          bytes,
          fileOptions: const FileOptions(contentType: 'image/jpeg', upsert: true),
        );
        final publicUrl = supabase.storage.from('avatars').getPublicUrl(filename);
        if (publicUrl.isNotEmpty) {
          finalUrl = publicUrl;
        }
      } catch (storageErr) {
        debugPrint('[RiderApp] Storage fallback a data URI: $storageErr');
      }

      await widget.sessionService.updateAvatar(finalUrl);
      if (ctx.mounted) {
        Navigator.pop(ctx);
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('¡Foto de perfil actualizada con éxito! 🎉'),
            backgroundColor: AppTheme.primary,
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    } catch (e) {
      debugPrint('[RiderApp] Error seleccionando imagen de perfil: $e');
    }
  }

  // --- MODAL: SUBIR / ACTUALIZAR FOTO DE PERFIL ---
  void _showAvatarPickerModal(BuildContext context, RiderUser rider) {
    final defaultAvatars = [
      'https://images.unsplash.com/photo-1534528741775-53994a69daeb?w=300',
      'https://images.unsplash.com/photo-1507003211169-0a1dd7228f2d?w=300',
      'https://images.unsplash.com/photo-1500648767791-00dcc994a43e?w=300',
      'https://images.unsplash.com/photo-1494790108377-be9c29b29330?w=300',
    ];
    final urlCtrl = TextEditingController(text: rider.avatarUrl ?? '');
    final isDark = widget.sessionService.isDarkMode;

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: isDark ? const Color(0xFF0F172A) : Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      builder: (ctx) => Padding(
        padding: EdgeInsets.only(
          left: 24,
          right: 24,
          top: 24,
          bottom: MediaQuery.of(ctx).viewInsets.bottom + 24,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Center(
              child: Container(
                width: 44,
                height: 4,
                decoration: BoxDecoration(
                  color: isDark ? Colors.white24 : Colors.grey.shade300,
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
            ),
            const SizedBox(height: 18),
            Text(
              'Actualizar Foto de Perfil',
              style: GoogleFonts.outfit(
                fontSize: 20,
                fontWeight: FontWeight.w800,
                color: isDark ? Colors.white : const Color(0xFF0F172A),
              ),
            ),
            const SizedBox(height: 6),
            Text(
              'Toma una foto, selecciona de tu galería o elige un avatar sugerido.',
              style: GoogleFonts.outfit(
                fontSize: 12,
                color: isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B),
              ),
            ),
            const SizedBox(height: 18),

            // Botones de carga directa desde el dispositivo
            Row(
              children: [
                Expanded(
                  child: ElevatedButton.icon(
                    onPressed: () => _pickAvatarFromDevice(ctx, ImageSource.camera, rider),
                    icon: const Icon(Icons.camera_alt_rounded, size: 18),
                    label: const Text('Cámara'),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppTheme.primary,
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(vertical: 13),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                      elevation: 0,
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: ElevatedButton.icon(
                    onPressed: () => _pickAvatarFromDevice(ctx, ImageSource.gallery, rider),
                    icon: const Icon(Icons.photo_library_rounded, size: 18),
                    label: const Text('Galería'),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: isDark ? const Color(0xFF1E293B) : const Color(0xFFF1F5F9),
                      foregroundColor: isDark ? Colors.white : const Color(0xFF0F172A),
                      padding: const EdgeInsets.symmetric(vertical: 13),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                        side: BorderSide(color: isDark ? Colors.white12 : const Color(0xFFE2E8F0)),
                      ),
                      elevation: 0,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 18),

            // Suggested Avatar Row
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceAround,
              children: defaultAvatars.map((url) {
                return GestureDetector(
                  onTap: () async {
                    await widget.sessionService.updateAvatar(url);
                    if (ctx.mounted) Navigator.pop(ctx);
                  },
                  child: CircleAvatar(
                    radius: 26,
                    backgroundImage: NetworkImage(url),
                  ),
                );
              }).toList(),
            ),
            const SizedBox(height: 16),

            // Or enter URL
            TextField(
              controller: urlCtrl,
              style: GoogleFonts.outfit(color: isDark ? Colors.white : const Color(0xFF0F172A)),
              decoration: InputDecoration(
                hintText: 'https://ejemplo.com/mifoto.jpg',
                labelText: 'O ingresa enlace URL',
                labelStyle: GoogleFonts.outfit(color: isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B)),
                filled: true,
                fillColor: isDark ? const Color(0xFF1E293B) : const Color(0xFFF8FAFC),
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide.none),
              ),
            ),
            const SizedBox(height: 14),

            ElevatedButton(
              onPressed: () async {
                final url = urlCtrl.text.trim();
                if (url.isNotEmpty) {
                  await widget.sessionService.updateAvatar(url);
                }
                if (ctx.mounted) Navigator.pop(ctx);
              },
              style: ElevatedButton.styleFrom(
                backgroundColor: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0),
                foregroundColor: isDark ? Colors.white : const Color(0xFF0F172A),
                padding: const EdgeInsets.symmetric(vertical: 13),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                elevation: 0,
              ),
              child: Text(
                'Guardar Enlace URL',
                style: GoogleFonts.outfit(fontSize: 14, fontWeight: FontWeight.w700),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildMethodChip(String title, bool isSelected, VoidCallback onTap) {
    return Expanded(
      child: GestureDetector(
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 10),
          decoration: BoxDecoration(
            color: isSelected ? AppTheme.primary.withOpacity(0.15) : const Color(0xFF1E293B),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: isSelected ? AppTheme.primary : const Color(0xFF334155),
              width: isSelected ? 1.5 : 1,
            ),
          ),
          child: Center(
            child: Text(
              title,
              style: GoogleFonts.outfit(
                fontSize: 11,
                fontWeight: isSelected ? FontWeight.w700 : FontWeight.w500,
                color: isSelected ? Colors.white : const Color(0xFF94A3B8),
              ),
            ),
          ),
        ),
      ),
    );
  }

  bool get _isDark => widget.sessionService.isDarkMode;
  Color get _cardColor => _isDark ? const Color(0xFF1E293B) : Colors.white;
  Color get _innerBgColor => _isDark ? const Color(0xFF0F172A) : const Color(0xFFF1F5F9);
  Color get _borderColor => _isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0);
  Color get _textColor => _isDark ? Colors.white : const Color(0xFF0F172A);
  Color get _mutedTextColor => _isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B);
  Color get _subtleBorderColor => _isDark ? Colors.white12 : const Color(0xFFE2E8F0);

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([_riderService, _dolarApi, widget.sessionService]),
      builder: (context, _) {
        final rider = widget.sessionService.currentRider;
        final activeOrder = _riderService.activeOrder;
        final availableOrders = _riderService.availableOrders;

        final isDark = widget.sessionService.isDarkMode;
        final bgColor = isDark ? AppTheme.darkBackground : AppTheme.lightBackground;
        final textColor = isDark ? Colors.white : const Color(0xFF0F172A);

        return Scaffold(
          backgroundColor: bgColor,
          appBar: AppBar(
            backgroundColor: bgColor,
            elevation: 0,
            leadingWidth: 54,
            leading: Padding(
              padding: const EdgeInsets.only(left: 12, top: 8, bottom: 8, right: 2),
              child: Container(
                decoration: BoxDecoration(
                  color: isDark ? const Color(0xFF1E293B) : Colors.white,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0),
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
                        : 'assets/images/logo-isotipo-rider.png',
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
            title: Row(
              children: [
                GestureDetector(
                  onTap: () {
                    if (rider != null) _showAvatarPickerModal(context, rider);
                  },
                  child: CircleAvatar(
                    radius: 16,
                    backgroundColor: AppTheme.primary.withOpacity(0.2),
                    backgroundImage: _getAvatarProvider(rider?.avatarUrl),
                    child: (rider?.avatarUrl == null || rider!.avatarUrl!.isEmpty)
                        ? const Icon(Icons.person_rounded, color: AppTheme.primary, size: 18)
                        : null,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        rider?.name ?? 'Repartidor',
                        style: GoogleFonts.outfit(fontSize: 14, fontWeight: FontWeight.w700, color: textColor),
                        overflow: TextOverflow.ellipsis,
                      ),
                      Text(
                        'Tasa BCV: Bs. ${_dolarApi.officialRate.toStringAsFixed(2)} / \$',
                        style: GoogleFonts.outfit(fontSize: 10, color: const Color(0xFF10B981), fontWeight: FontWeight.w700),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            actions: [
              IconButton(
                onPressed: () => widget.sessionService.toggleTheme(),
                tooltip: isDark ? 'Cambiar a modo claro' : 'Cambiar a modo oscuro',
                icon: Icon(
                  isDark ? Icons.light_mode_rounded : Icons.dark_mode_rounded,
                  color: isDark ? Colors.amber : const Color(0xFF475569),
                  size: 20,
                ),
              ),
              GestureDetector(
                onTap: () {
                  final isVerifiedRider =
                      (rider?.isCertified == true) &&
                      ((rider?.verificationStatus ?? 'pending') == 'verified');
                  if (!isVerifiedRider) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        content: Text(
                          rider?.verificationStatus == 'rejected'
                              ? 'Tu documentación fue rechazada. Reenvía tu cédula y selfie para poder conectarte.'
                              : 'Tu cuenta está en revisión de seguridad. Podrás conectarte cuando el administrador la apruebe.',
                        ),
                        backgroundColor: rider?.verificationStatus == 'rejected'
                            ? Colors.redAccent
                            : Colors.amber.shade800,
                      ),
                    );
                    return;
                  }
                  widget.sessionService.toggleOnlineStatus();
                },
                child: Container(
                  margin: const EdgeInsets.only(right: 12),
                  padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
                  decoration: BoxDecoration(
                    color: ((rider?.isCertified == true) && (rider?.verificationStatus == 'verified') && (rider?.isOnline ?? true))
                        ? AppTheme.primary.withOpacity(0.15)
                        : Colors.redAccent.withOpacity(0.15),
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(
                      color: ((rider?.isCertified == true) && (rider?.verificationStatus == 'verified') && (rider?.isOnline ?? true))
                          ? AppTheme.primary.withOpacity(0.4)
                          : Colors.redAccent.withOpacity(0.4),
                    ),
                  ),
                  child: Row(
                    children: [
                      Container(
                        width: 8,
                        height: 8,
                        decoration: BoxDecoration(
                          color: ((rider?.isCertified == true) && (rider?.verificationStatus == 'verified') && (rider?.isOnline ?? true))
                              ? AppTheme.primary
                              : (rider?.verificationStatus == 'rejected' ? Colors.redAccent : Colors.amber),
                          shape: BoxShape.circle,
                        ),
                      ),
                      const SizedBox(width: 6),
                      Text(
                        (rider?.isCertified != true || rider?.verificationStatus != 'verified')
                            ? (rider?.verificationStatus == 'rejected' ? 'RECHAZADO' : 'EN REVISIÓN')
                            : ((rider?.isOnline ?? true) ? 'EN LÍNEA' : 'OFFLINE'),
                        style: GoogleFonts.outfit(
                          fontSize: 10,
                          fontWeight: FontWeight.w800,
                          color: ((rider?.isCertified == true) && (rider?.verificationStatus == 'verified') && (rider?.isOnline ?? true))
                              ? AppTheme.primary
                              : (rider?.verificationStatus == 'rejected' ? Colors.redAccent : Colors.amber),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
          body: IndexedStack(
            index: _selectedTab,
            children: [
              _buildRadarTab(activeOrder, availableOrders),
              _buildWalletTab(),
              _buildProfileTab(rider),
            ],
          ),
          bottomNavigationBar: Container(
            decoration: BoxDecoration(
              border: Border(top: BorderSide(color: _borderColor, width: 1)),
            ),
            child: NavigationBar(
              selectedIndex: _selectedTab,
              onDestinationSelected: (idx) => setState(() => _selectedTab = idx),
              backgroundColor: _isDark ? const Color(0xFF0F172A) : Colors.white,
              indicatorColor: AppTheme.primary.withOpacity(0.15),
              destinations: [
                NavigationDestination(
                  icon: Icon(Icons.radar_rounded, color: _mutedTextColor),
                  selectedIcon: const Icon(Icons.radar_rounded, color: AppTheme.primary),
                  label: 'Radar',
                ),
                NavigationDestination(
                  icon: Icon(Icons.account_balance_wallet_outlined, color: _mutedTextColor),
                  selectedIcon: const Icon(Icons.account_balance_wallet_rounded, color: AppTheme.primary),
                  label: 'Billetera',
                ),
                NavigationDestination(
                  icon: Icon(Icons.person_outline_rounded, color: _mutedTextColor),
                  selectedIcon: const Icon(Icons.person_rounded, color: AppTheme.primary),
                  label: 'Perfil',
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildGpsStatusBanner() {
    final riderId = widget.sessionService.currentRider?.id;
    if (_locationService.permissionDenied) {
      return GestureDetector(
        onTap: () {
          if (riderId != null) _initLocationTrackingWithDisclosure(riderId);
        },
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          decoration: BoxDecoration(
            color: Colors.amber.shade900.withOpacity(0.2),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: Colors.amber.shade600.withOpacity(0.5)),
          ),
          child: Row(
            children: [
              const Icon(Icons.location_off_rounded, color: Colors.amber, size: 18),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  'GPS Desactivado: Toca aquí para activar los permisos de ubicación satelital.',
                  style: GoogleFonts.outfit(
                    fontSize: 11,
                    color: _isDark ? Colors.amber.shade300 : Colors.amber.shade900,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    }

    if (_locationService.isGpsActive && _locationService.currentPosition != null) {
      final pos = _locationService.currentPosition!;
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        decoration: BoxDecoration(
          color: const Color(0xFF10B981).withOpacity(0.12),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: const Color(0xFF10B981).withOpacity(0.35)),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Row(
              children: [
                Container(
                  width: 8,
                  height: 8,
                  decoration: const BoxDecoration(
                    color: Color(0xFF10B981),
                    shape: BoxShape.circle,
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  'GPS Satelital Transmitiendo',
                  style: GoogleFonts.outfit(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    color: _isDark ? const Color(0xFF34D399) : const Color(0xFF059669),
                  ),
                ),
              ],
            ),
            Text(
              '${pos.latitude.toStringAsFixed(4)}, ${pos.longitude.toStringAsFixed(4)}',
              style: GoogleFonts.spaceMono(
                fontSize: 10,
                color: _isDark ? const Color(0xFF6EE7B7) : const Color(0xFF047857),
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
      decoration: BoxDecoration(
        color: _cardColor,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: _subtleBorderColor),
      ),
      child: Row(
        children: [
          const SizedBox(
            width: 10,
            height: 10,
            child: CircularProgressIndicator(strokeWidth: 2, color: AppTheme.primary),
          ),
          const SizedBox(width: 10),
          Text(
            'Conectando antena GPS satelital...',
            style: GoogleFonts.outfit(fontSize: 11, color: _mutedTextColor),
          ),
        ],
      ),
    );
  }

  Widget _buildVerificationGateCard(RiderUser rider) {
    final isRejected = rider.verificationStatus == 'rejected';
    final accent = isRejected ? Colors.redAccent : Colors.amber.shade600;

    return Container(
      padding: const EdgeInsets.all(22),
      decoration: BoxDecoration(
        color: _cardColor,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: accent.withOpacity(0.5), width: 1.5),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Container(
                width: 48,
                height: 48,
                decoration: BoxDecoration(
                  color: accent.withOpacity(0.15),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Icon(
                  isRejected ? Icons.gpp_bad_rounded : Icons.verified_user_rounded,
                  color: accent,
                  size: 26,
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      isRejected ? 'Documentación Rechazada' : 'Verificación en Revisión',
                      style: GoogleFonts.outfit(
                        fontSize: 18,
                        fontWeight: FontWeight.w800,
                        color: _textColor,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      isRejected
                          ? 'Corrige tus fotos para activar tu cuenta'
                          : 'Aprobación manual pendiente antes de recibir órdenes',
                      style: GoogleFonts.outfit(
                        fontSize: 12,
                        color: _mutedTextColor,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          if (rider.verificationScore != null) ...[
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(
                color: _innerBgColor,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: _borderColor),
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    'Pre-verificación IA biométrica',
                    style: GoogleFonts.outfit(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: _mutedTextColor,
                    ),
                  ),
                  Text(
                    '${rider.verificationScore}/100',
                    style: GoogleFonts.outfit(
                      fontSize: 13,
                      fontWeight: FontWeight.w800,
                      color: (rider.verificationScore ?? 0) >= 75
                          ? AppTheme.primary
                          : Colors.amber,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
          ],
          Text(
            isRejected
                ? (rider.verificationNotes?.isNotEmpty == true
                    ? 'Motivo: ${rider.verificationNotes}'
                    : 'Tus documentos no pudieron ser validados. Por favor sube fotos nítidas de tu cédula y tu selfie frontal en vivo.')
                : 'Tu cédula y selfie ya pasaron el filtro inicial y están siendo revisadas por el equipo administrador de Pídetelo. En cuanto sean aprobadas, podrás conectarte y recibir pedidos.',
            style: GoogleFonts.outfit(
              fontSize: 13,
              height: 1.5,
              color: _textColor,
            ),
          ),
          const SizedBox(height: 18),
          if (isRejected)
            ElevatedButton.icon(
              style: ElevatedButton.styleFrom(
                backgroundColor: AppTheme.primary,
                foregroundColor: Colors.white,
                padding: const EdgeInsets.symmetric(vertical: 14),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
              ),
              onPressed: () => _showResubmitDocumentsSheet(context),
              icon: const Icon(Icons.upload_file_rounded, size: 18),
              label: Text(
                'Reenviar Cédula y Selfie',
                style: GoogleFonts.outfit(fontWeight: FontWeight.w800, fontSize: 14),
              ),
            )
          else
            OutlinedButton.icon(
              style: OutlinedButton.styleFrom(
                foregroundColor: AppTheme.primary,
                side: BorderSide(color: AppTheme.primary.withOpacity(0.5)),
                padding: const EdgeInsets.symmetric(vertical: 13),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
              ),
              onPressed: () async {
                await widget.sessionService.refreshRiderVerificationStatus();
                if (!mounted) return;
                final nowCertified = widget.sessionService.currentRider?.isCertified == true;
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(
                    content: Text(
                      nowCertified
                          ? '¡Tu cuenta ya fue aprobada! Ya puedes recibir órdenes.'
                          : 'Tu solicitud sigue en revisión. Intenta de nuevo en unos minutos.',
                    ),
                  ),
                );
              },
              icon: const Icon(Icons.refresh_rounded, size: 18),
              label: Text(
                'Actualizar Estado de Verificación',
                style: GoogleFonts.outfit(fontWeight: FontWeight.w700, fontSize: 13),
              ),
            ),
        ],
      ),
    );
  }

  void _showResubmitDocumentsSheet(BuildContext context) {
    String? docBase64;
    String? selfieBase64;
    bool isSubmitting = false;
    final picker = ImagePicker();

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: _cardColor,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) {
          Future<void> pickImg(bool isSelfie) async {
            final XFile? picked = await picker.pickImage(
              source: ImageSource.camera,
              preferredCameraDevice: isSelfie ? CameraDevice.front : CameraDevice.rear,
              imageQuality: 78,
              maxWidth: 1200,
            );
            if (picked == null) return;
            final bytes = await picked.readAsBytes();
            final b64 = base64Encode(bytes);
            setModalState(() {
              if (isSelfie) {
                selfieBase64 = b64;
              } else {
                docBase64 = b64;
              }
            });
          }

          return Padding(
            padding: EdgeInsets.only(
              left: 20,
              right: 20,
              top: 20,
              bottom: MediaQuery.of(ctx).viewInsets.bottom + 24,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'Reenviar Documentos KYC',
                  style: GoogleFonts.outfit(
                    fontSize: 18,
                    fontWeight: FontWeight.w800,
                    color: _textColor,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  'Toma fotografías nítidas y con buena iluminación de tu cédula y tu rostro.',
                  style: GoogleFonts.outfit(fontSize: 12.5, color: _mutedTextColor),
                ),
                const SizedBox(height: 16),
                OutlinedButton.icon(
                  onPressed: isSubmitting ? null : () => pickImg(false),
                  icon: Icon(
                    docBase64 != null ? Icons.check_circle_rounded : Icons.badge_rounded,
                    color: docBase64 != null ? AppTheme.primary : _mutedTextColor,
                  ),
                  label: Text(
                    docBase64 != null ? 'Cédula capturada ✓' : 'Tomar foto de Cédula',
                    style: GoogleFonts.outfit(fontWeight: FontWeight.w700, color: _textColor),
                  ),
                ),
                const SizedBox(height: 10),
                OutlinedButton.icon(
                  onPressed: isSubmitting ? null : () => pickImg(true),
                  icon: Icon(
                    selfieBase64 != null ? Icons.check_circle_rounded : Icons.face_rounded,
                    color: selfieBase64 != null ? AppTheme.primary : _mutedTextColor,
                  ),
                  label: Text(
                    selfieBase64 != null ? 'Selfie capturada ✓' : 'Tomar Selfie en vivo',
                    style: GoogleFonts.outfit(fontWeight: FontWeight.w700, color: _textColor),
                  ),
                ),
                const SizedBox(height: 16),
                ElevatedButton(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppTheme.primary,
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                  ),
                  onPressed: (isSubmitting || docBase64 == null || selfieBase64 == null)
                      ? null
                      : () async {
                          setModalState(() => isSubmitting = true);
                          final ok = await widget.sessionService.resubmitVerificationDocuments(
                            idDocumentBase64: docBase64!,
                            selfieBase64: selfieBase64!,
                          );
                          if (!ctx.mounted) return;
                          Navigator.of(ctx).pop();
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(
                              content: Text(
                                ok
                                    ? 'Documentos validados por IA y enviados a revisión.'
                                    : (widget.sessionService.lastErrorMessage ??
                                        'No se pudieron validar las imágenes.'),
                              ),
                              backgroundColor: ok ? AppTheme.primary : Colors.redAccent,
                            ),
                          );
                        },
                  child: isSubmitting
                      ? const SizedBox(
                          height: 18,
                          width: 18,
                          child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                        )
                      : Text(
                          'Enviar para Verificación IA',
                          style: GoogleFonts.outfit(fontWeight: FontWeight.w800),
                        ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _buildRadarTab(DeliveryOrder? activeOrder, List<DeliveryOrder> availableOrders) {
    final rider = widget.sessionService.currentRider;
    final isVerifiedRider =
        rider != null && rider.isCertified && rider.verificationStatus == 'verified';

    if (rider != null && !isVerifiedRider) {
      return RefreshIndicator(
        onRefresh: () => widget.sessionService.refreshRiderVerificationStatus(),
        color: AppTheme.primary,
        backgroundColor: _cardColor,
        child: ListView(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 20),
          children: [
            _buildVerificationGateCard(rider),
          ],
        ),
      );
    }

    return RefreshIndicator(
      onRefresh: () => _riderService.fetchAvailableOrders(),
      color: AppTheme.primary,
      backgroundColor: _cardColor,
      child: ListView(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        children: [
          _buildGpsStatusBanner(),
          const SizedBox(height: 12),
          // Active Delivery Banner
          if (activeOrder != null) ...[
            if (!_riderService.isAcceptedByRider) ...[
              // Card: Nueva Asignación - Rider debe ACEPTAR o RECHAZAR
              Container(
                padding: const EdgeInsets.all(18),
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    colors: [
                      _cardColor,
                      Colors.amber.shade900.withOpacity(_isDark ? 0.25 : 0.12),
                    ],
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                  ),
                  borderRadius: BorderRadius.circular(22),
                  border: Border.all(color: Colors.amber.shade600, width: 2.0),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.amber.shade900.withOpacity(0.3),
                      blurRadius: 16,
                      offset: const Offset(0, 6),
                    ),
                  ],
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                          decoration: BoxDecoration(
                            color: Colors.amber.shade600,
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Icon(Icons.notifications_active_rounded, size: 13, color: Colors.black),
                              const SizedBox(width: 4),
                              Text(
                                'NUEVO PEDIDO ASIGNADO',
                                style: GoogleFonts.outfit(
                                  fontSize: 10,
                                  fontWeight: FontWeight.w900,
                                  color: Colors.black,
                                ),
                              ),
                            ],
                          ),
                        ),
                        Text(
                          activeOrder.orderNumber,
                          style: GoogleFonts.outfit(
                            fontSize: 14,
                            fontWeight: FontWeight.w800,
                            color: _textColor,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    if (activeOrder.isAgeRestricted) ...[
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                        decoration: BoxDecoration(
                          color: const Color(0xFFE11D48).withOpacity(0.18),
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(color: const Color(0xFFE11D48), width: 1.2),
                        ),
                        child: Row(
                          children: [
                            const Text('🔞', style: TextStyle(fontSize: 16)),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                'PEDIDO +18 — Solicitar Cédula al Cliente al Entregar',
                                style: GoogleFonts.outfit(
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w800,
                                  color: _isDark ? const Color(0xFFFDA4AF) : const Color(0xFFBE123C),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 10),
                    ],
                    Text(
                      'Comercio: ${activeOrder.merchantName}',
                      style: GoogleFonts.outfit(
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                        color: _isDark ? Colors.amber.shade300 : Colors.amber.shade800,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Cliente: ${activeOrder.customerName}',
                      style: GoogleFonts.outfit(
                        fontSize: 18,
                        fontWeight: FontWeight.w800,
                        color: _textColor,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Row(
                      children: [
                        Icon(Icons.location_on_outlined, size: 15, color: _mutedTextColor),
                        const SizedBox(width: 4),
                        Expanded(
                          child: Text(
                            activeOrder.customerAddress,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: GoogleFonts.outfit(fontSize: 12, color: _mutedTextColor),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                      decoration: BoxDecoration(
                        color: _isDark ? Colors.black26 : _innerBgColor,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text('Tu Ganancia:', style: GoogleFonts.outfit(fontSize: 12, color: _isDark ? Colors.white70 : _mutedTextColor)),
                          Text(
                            _dolarApi.formatUsdWithBs(activeOrder.deliveryFee),
                            style: GoogleFonts.outfit(
                              fontSize: 15,
                              fontWeight: FontWeight.w900,
                              color: const Color(0xFF10B981),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 14),
                    Row(
                      children: [
                        // Botón Rechazar
                        Expanded(
                          child: OutlinedButton.icon(
                            onPressed: () async {
                              final confirm = await showDialog<bool>(
                                context: context,
                                builder: (ctx) => AlertDialog(
                                  backgroundColor: const Color(0xFF0F172A),
                                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
                                  title: Text('¿Rechazar Pedido?', style: GoogleFonts.outfit(color: Colors.white, fontWeight: FontWeight.bold)),
                                  content: Text(
                                    'El pedido quedará liberado para que el comercio lo asigne a otro repartidor disponible.',
                                    style: GoogleFonts.outfit(color: const Color(0xFF94A3B8), fontSize: 13),
                                  ),
                                  actions: [
                                    TextButton(
                                      onPressed: () => Navigator.pop(ctx, false),
                                      child: const Text('Cancelar'),
                                    ),
                                    ElevatedButton(
                                      onPressed: () => Navigator.pop(ctx, true),
                                      style: ElevatedButton.styleFrom(
                                        backgroundColor: Colors.redAccent,
                                        foregroundColor: Colors.white,
                                      ),
                                      child: const Text('Sí, Rechazar'),
                                    ),
                                  ],
                                ),
                              );

                              if (confirm == true) {
                                await _riderService.rejectAssignedOrder();
                                if (context.mounted) {
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    const SnackBar(
                                      content: Text('Pedido rechazado. El comercio fue notificado.'),
                                      backgroundColor: Colors.redAccent,
                                    ),
                                  );
                                }
                              }
                            },
                            icon: const Icon(Icons.close_rounded, color: Colors.redAccent, size: 18),
                            label: Text('Rechazar', style: GoogleFonts.outfit(color: Colors.redAccent, fontWeight: FontWeight.w700)),
                            style: OutlinedButton.styleFrom(
                              side: const BorderSide(color: Colors.redAccent, width: 1.5),
                              padding: const EdgeInsets.symmetric(vertical: 12),
                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        // Botón Aceptar
                        Expanded(
                          child: ElevatedButton.icon(
                            onPressed: () async {
                              await _riderService.acceptAssignedOrder();
                              if (context.mounted) {
                                ScaffoldMessenger.of(context).showSnackBar(
                                  const SnackBar(
                                    content: Text('¡Pedido aceptado! Ve al comercio a recogerlo.'),
                                    backgroundColor: Color(0xFF10B981),
                                  ),
                                );
                              }
                            },
                            icon: const Icon(Icons.check_rounded, size: 18),
                            label: Text('Aceptar Pedido', style: GoogleFonts.outfit(fontWeight: FontWeight.w800)),
                            style: ElevatedButton.styleFrom(
                              backgroundColor: const Color(0xFF10B981),
                              foregroundColor: Colors.white,
                              padding: const EdgeInsets.symmetric(vertical: 12),
                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 18),
            ] else ...[
              // Card: Pedido Aceptado - En Proceso / En Camino
              Container(
                padding: const EdgeInsets.all(18),
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    colors: [
                      _cardColor,
                      AppTheme.primary.withOpacity(_isDark ? 0.15 : 0.08),
                    ],
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                  ),
                  borderRadius: BorderRadius.circular(22),
                  border: Border.all(color: AppTheme.primary.withOpacity(0.4), width: 1.5),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                          decoration: BoxDecoration(
                            color: AppTheme.primary,
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Text(
                            activeOrder.status == OrderDeliveryStatus.onTheWay
                                ? 'EN RUTA AL CLIENTE'
                                : (activeOrder.status == OrderDeliveryStatus.atMerchant
                                    ? 'EN EL COMERCIO (ESPERANDO PEDIDO)'
                                    : 'PEDIDO ACEPTADO (IR A RECOGER)'),
                            style: GoogleFonts.outfit(
                              fontSize: 10,
                              fontWeight: FontWeight.w800,
                              color: Colors.white,
                            ),
                          ),
                        ),
                        Text(
                          activeOrder.orderNumber,
                          style: GoogleFonts.outfit(
                            fontSize: 14,
                            fontWeight: FontWeight.w700,
                            color: _textColor,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    if (activeOrder.isAgeRestricted) ...[
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                        decoration: BoxDecoration(
                          color: const Color(0xFFE11D48).withOpacity(0.18),
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(color: const Color(0xFFE11D48), width: 1.2),
                        ),
                        child: Row(
                          children: [
                            const Text('🔞', style: TextStyle(fontSize: 16)),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                'PEDIDO +18 — Solicitar Cédula al Cliente al Entregar',
                                style: GoogleFonts.outfit(
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w800,
                                  color: _isDark ? const Color(0xFFFDA4AF) : const Color(0xFFBE123C),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 10),
                    ],
                    Text(
                      'Comercio: ${activeOrder.merchantName}',
                      style: GoogleFonts.outfit(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: _isDark ? Colors.white70 : _mutedTextColor,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      activeOrder.customerName,
                      style: GoogleFonts.outfit(
                        fontSize: 18,
                        fontWeight: FontWeight.w800,
                        color: _textColor,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Row(
                      children: [
                        Icon(Icons.location_on_outlined, size: 15, color: _mutedTextColor),
                        const SizedBox(width: 4),
                        Expanded(
                          child: Text(
                            activeOrder.customerAddress,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: GoogleFonts.outfit(fontSize: 12, color: _mutedTextColor),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Text(
                      'Ganancia: ${_dolarApi.formatUsdWithBs(activeOrder.deliveryFee)}',
                      style: GoogleFonts.outfit(
                        fontSize: 14,
                        fontWeight: FontWeight.w800,
                        color: AppTheme.primary,
                      ),
                    ),
                    const SizedBox(height: 14),
                    ElevatedButton.icon(
                      onPressed: () {
                        Navigator.of(context).push(
                          MaterialPageRoute(
                            builder: (_) => RiderNavigationScreen(order: activeOrder),
                          ),
                        );
                      },
                      icon: const Icon(Icons.navigation_rounded),
                      label: const Text('Ver Ruta GPS y Continuar'),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: AppTheme.primary,
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 18),
            ],
          ],

          // Radar Title
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                'Radar de Pedidos Disponibles',
                style: GoogleFonts.outfit(
                  fontSize: 17,
                  fontWeight: FontWeight.w800,
                  color: _textColor,
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  color: _cardColor,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: _borderColor),
                ),
                child: Text(
                  '${availableOrders.length} en radar',
                  style: GoogleFonts.outfit(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: AppTheme.primary,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),

          if (availableOrders.isEmpty)
            Container(
              padding: const EdgeInsets.symmetric(vertical: 48, horizontal: 24),
              decoration: BoxDecoration(
                color: _cardColor,
                borderRadius: BorderRadius.circular(20),
                border: Border.all(color: _borderColor),
              ),
              child: Column(
                children: [
                  Icon(Icons.radar_rounded, size: 48, color: AppTheme.primary.withOpacity(0.5)),
                  const SizedBox(height: 14),
                  Text(
                    'Buscando pedidos cercanos...',
                    style: GoogleFonts.outfit(
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                      color: _textColor,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'Mantén la app abierta. En cuanto un comercio te asigne un pedido aparecerá aquí en tiempo real.',
                    textAlign: TextAlign.center,
                    style: GoogleFonts.outfit(fontSize: 12, color: _mutedTextColor),
                  ),
                ],
              ),
            )
          else
            ...availableOrders.map((ord) => _buildOrderCard(ord)),
        ],
      ),
    );
  }

  Widget _buildOrderCard(DeliveryOrder ord) {
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: _cardColor,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: _borderColor),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: Row(
                  children: [
                    Flexible(
                      child: Text(
                        ord.merchantName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: GoogleFonts.outfit(
                          fontSize: 16,
                          fontWeight: FontWeight.w800,
                          color: _textColor,
                        ),
                      ),
                    ),
                    if (ord.isAgeRestricted) ...[
                      const SizedBox(width: 6),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                        decoration: BoxDecoration(
                          color: const Color(0xFFE11D48),
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Text(
                          '🔞 +18',
                          style: GoogleFonts.outfit(
                            fontSize: 9.5,
                            fontWeight: FontWeight.w900,
                            color: Colors.white,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Text(
                '+${_dolarApi.formatUsdWithBs(ord.deliveryFee)}',
                style: GoogleFonts.outfit(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w800,
                  color: AppTheme.primary,
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Row(
            children: [
              const Icon(Icons.storefront_rounded, size: 14, color: AppTheme.orangeAccent),
              const SizedBox(width: 4),
              Expanded(
                child: Text(
                  ord.merchantAddress,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: GoogleFonts.outfit(fontSize: 12, color: _mutedTextColor),
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Row(
            children: [
              const Icon(Icons.location_on_rounded, size: 14, color: Colors.blueAccent),
              const SizedBox(width: 4),
              Expanded(
                child: Text(
                  ord.customerAddress,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: GoogleFonts.outfit(fontSize: 12, color: _mutedTextColor),
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          ElevatedButton(
            onPressed: () async {
              final rider = widget.sessionService.currentRider;
              if (rider == null) return;
              final ok = await _riderService.acceptOrder(ord, rider);
              if (ok && mounted) {
                Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) => RiderNavigationScreen(order: _riderService.activeOrder ?? ord),
                  ),
                );
              }
            },
            style: ElevatedButton.styleFrom(
              backgroundColor: AppTheme.primary,
              foregroundColor: Colors.white,
              padding: const EdgeInsets.symmetric(vertical: 12),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
            ),
            child: Text(
              'Aceptar Entrega',
              style: GoogleFonts.outfit(fontSize: 14, fontWeight: FontWeight.w700),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildWalletTab() {
    final balance = _riderService.availableBalance;
    final totalEarned = _riderService.totalEarnings;
    final completedCount = _riderService.completedDeliveriesCount;
    final payouts = _riderService.payoutHistory;
    final merchantBalances = _riderService.merchantBalances;
    final rider = widget.sessionService.currentRider;

    return RefreshIndicator(
      color: AppTheme.primary,
      backgroundColor: _cardColor,
      onRefresh: () async {
        await _riderService.fetchCompletedDeliveriesFromSupabase();
        await _riderService.fetchWithdrawalsFromSupabase();
      },
      child: ListView(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      children: [
        // Balance Card with live BCV
        Container(
          padding: const EdgeInsets.all(22),
          decoration: BoxDecoration(
            gradient: const LinearGradient(
              colors: [Color(0xFF064E3B), Color(0xFF047857)],
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
            ),
            borderRadius: BorderRadius.circular(24),
            boxShadow: [
              BoxShadow(
                color: AppTheme.primary.withOpacity(0.3),
                blurRadius: 16,
                offset: const Offset(0, 6),
              ),
            ],
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Saldo Disponible',
                style: GoogleFonts.outfit(fontSize: 14, color: Colors.white70, fontWeight: FontWeight.w600),
              ),
              const SizedBox(height: 6),
              Text(
                '\$${balance.toStringAsFixed(2)}',
                style: GoogleFonts.outfit(
                  fontSize: 34,
                  fontWeight: FontWeight.w900,
                  color: Colors.white,
                ),
              ),
              Text(
                '≈ Bs. ${_dolarApi.toBs(balance).toStringAsFixed(2)} (Tasa BCV Oficial)',
                style: GoogleFonts.outfit(fontSize: 13, color: const Color(0xFFA7F3D0), fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 18),
              Row(
                children: [
                  Expanded(
                    child: merchantBalances.any((m) => m.isOnDemand && m.availableBalance > 0)
                        ? ElevatedButton.icon(
                            onPressed: () => _showWithdrawalModal(context),
                            icon: const Icon(Icons.arrow_upward_rounded, size: 16),
                            label: Text('Retirar Ganancias (Libre Demanda)', style: GoogleFonts.outfit(fontWeight: FontWeight.w700)),
                            style: ElevatedButton.styleFrom(
                              backgroundColor: Colors.white,
                              foregroundColor: const Color(0xFF064E3B),
                              padding: const EdgeInsets.symmetric(vertical: 12),
                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                            ),
                          )
                        : Container(
                            padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 14),
                            decoration: BoxDecoration(
                              color: Colors.black.withOpacity(0.2),
                              borderRadius: BorderRadius.circular(14),
                              border: Border.all(color: Colors.white24),
                            ),
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                const Icon(Icons.event_available_rounded, size: 16, color: Color(0xFFA7F3D0)),
                                const SizedBox(width: 8),
                                Flexible(
                                  child: Text(
                                    'Liquidación automática por corte programado',
                                    style: GoogleFonts.outfit(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w700,
                                      color: Colors.white,
                                    ),
                                    textAlign: TextAlign.center,
                                  ),
                                ),
                              ],
                            ),
                          ),
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 20),

        // Saldos Disponibles por Comercio
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(
              'Saldos por Comercio',
              style: GoogleFonts.outfit(fontSize: 16, fontWeight: FontWeight.w800, color: _textColor),
            ),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
              decoration: BoxDecoration(
                color: _cardColor,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: _borderColor),
              ),
              child: Text(
                '${merchantBalances.length} locales',
                style: GoogleFonts.outfit(fontSize: 11, color: _mutedTextColor, fontWeight: FontWeight.w600),
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),

        if (merchantBalances.isEmpty)
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: _cardColor,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: _borderColor),
            ),
            child: Row(
              children: [
                Icon(Icons.storefront_rounded, color: _mutedTextColor),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    'Aquí verás el balance acumulado y disponible para retirar de cada restaurante o tienda donde realices entregas.',
                    style: GoogleFonts.outfit(fontSize: 12, color: _mutedTextColor),
                  ),
                ),
              ],
            ),
          )
        else
          ...merchantBalances.map((m) {
            final hasBalance = m.availableBalance > 0;
            return Container(
              margin: const EdgeInsets.only(bottom: 10),
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: _cardColor,
                borderRadius: BorderRadius.circular(18),
                border: Border.all(
                  color: hasBalance ? AppTheme.primary.withOpacity(0.35) : _borderColor,
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      Container(
                        padding: const EdgeInsets.all(8),
                        decoration: BoxDecoration(
                          color: hasBalance ? AppTheme.primary.withOpacity(0.15) : _innerBgColor,
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Icon(
                          Icons.store_rounded,
                          color: hasBalance ? AppTheme.primary : _mutedTextColor,
                          size: 20,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              m.merchantName,
                              style: GoogleFonts.outfit(
                                fontSize: 14,
                                fontWeight: FontWeight.w800,
                                color: _textColor,
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                            const SizedBox(height: 2),
                            Text(
                              '${m.ordersCount} entregas realizadas',
                              style: GoogleFonts.outfit(fontSize: 11, color: _mutedTextColor),
                            ),
                          ],
                        ),
                      ),
                      if (hasBalance)
                        m.isOnDemand
                            ? ElevatedButton(
                                onPressed: () => _showWithdrawalModal(context, m),
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: AppTheme.primary,
                                  foregroundColor: Colors.white,
                                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                                  minimumSize: Size.zero,
                                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                                ),
                                child: Text(
                                  'Retirar',
                                  style: GoogleFonts.outfit(fontSize: 12, fontWeight: FontWeight.w700),
                                ),
                              )
                            : Container(
                                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                                decoration: BoxDecoration(
                                  color: _innerBgColor,
                                  borderRadius: BorderRadius.circular(10),
                                  border: Border.all(color: _subtleBorderColor),
                                ),
                                child: Text(
                                  'Programado',
                                  style: GoogleFonts.outfit(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w700,
                                    color: _isDark ? const Color(0xFFA7F3D0) : const Color(0xFF047857),
                                  ),
                                ),
                              ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  // Banner informativo de cronograma de liquidación del comercio
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                    decoration: BoxDecoration(
                      color: m.isOnDemand
                          ? AppTheme.primary.withOpacity(0.08)
                          : _innerBgColor,
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(
                        color: m.isOnDemand
                            ? AppTheme.primary.withOpacity(0.2)
                            : _subtleBorderColor,
                      ),
                    ),
                    child: Row(
                      children: [
                        Icon(
                          m.isOnDemand ? Icons.flash_on_rounded : Icons.calendar_today_rounded,
                          size: 13,
                          color: m.isOnDemand ? AppTheme.primary : _mutedTextColor,
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            m.scheduleDescription,
                            style: GoogleFonts.outfit(
                              fontSize: 11,
                              color: m.isOnDemand
                                  ? AppTheme.primary
                                  : (_isDark ? const Color(0xFFCBD5E1) : const Color(0xFF475569)),
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                    decoration: BoxDecoration(
                      color: _innerBgColor,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Disponible a cobrar',
                              style: GoogleFonts.outfit(fontSize: 10, color: _mutedTextColor, fontWeight: FontWeight.w600),
                            ),
                            Text(
                              _dolarApi.formatUsdWithBs(m.availableBalance),
                              style: GoogleFonts.outfit(
                                fontSize: 13,
                                fontWeight: FontWeight.w800,
                                color: hasBalance
                                    ? AppTheme.primary
                                    : (_isDark ? Colors.white70 : const Color(0xFF334155)),
                              ),
                            ),
                          ],
                        ),
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: [
                            Text(
                              'Total generado',
                              style: GoogleFonts.outfit(fontSize: 10, color: _mutedTextColor, fontWeight: FontWeight.w600),
                            ),
                            Text(
                              '\$${m.totalEarned.toStringAsFixed(2)}',
                              style: GoogleFonts.outfit(
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                                color: _isDark ? Colors.white70 : const Color(0xFF334155),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            );
          }),
        const SizedBox(height: 18),

        // Accounts section (Item 5)
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(
              'Métodos de Retiro Verificados',
              style: GoogleFonts.outfit(fontSize: 16, fontWeight: FontWeight.w800, color: _textColor),
            ),
            TextButton.icon(
              onPressed: () {
                if (rider != null) _showAddAccountModal(context, rider);
              },
              icon: const Icon(Icons.add, size: 16, color: AppTheme.primary),
              label: Text('Agregar', style: GoogleFonts.outfit(color: AppTheme.primary, fontWeight: FontWeight.w700)),
            ),
          ],
        ),
        const SizedBox(height: 6),

        if (rider?.paymentAccounts.isEmpty ?? true)
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: _cardColor,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: _borderColor),
            ),
            child: Row(
              children: [
                Icon(Icons.warning_amber_rounded, color: _isDark ? Colors.amberAccent : const Color(0xFFD97706)),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    'No tienes cuentas registradas. Agrega tu Pago Móvil o cuenta bancaria personal para poder retirar.',
                    style: GoogleFonts.outfit(fontSize: 12, color: _mutedTextColor),
                  ),
                ),
              ],
            ),
          )
        else
          ...rider!.paymentAccounts.map((acc) {
            return Container(
              margin: const EdgeInsets.only(bottom: 8),
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: _cardColor,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: _borderColor),
              ),
              child: Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: AppTheme.primary.withOpacity(0.12),
                      shape: BoxShape.circle,
                    ),
                    child: const Icon(Icons.verified_user_rounded, color: AppTheme.primary, size: 18),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '${acc.bank} (${acc.type.toUpperCase()})',
                          style: GoogleFonts.outfit(fontSize: 13, fontWeight: FontWeight.w700, color: _textColor),
                        ),
                        Text(
                          '${acc.accountNumber} • ${acc.holderName} (${acc.nationalId})',
                          style: GoogleFonts.outfit(fontSize: 11, color: _mutedTextColor),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.delete_outline_rounded, color: Colors.redAccent, size: 18),
                    onPressed: () => widget.sessionService.deletePaymentAccount(acc.id),
                  ),
                ],
              ),
            );
          }),
        const SizedBox(height: 18),

        // Metrics Grid
        Row(
          children: [
            Expanded(
              child: _buildMetricCard(
                'Entregas Hechas',
                '$completedCount',
                Icons.check_circle_outline_rounded,
                AppTheme.primary,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: _buildMetricCard(
                'Total Generado',
                _dolarApi.formatUsdWithBs(totalEarned),
                Icons.trending_up_rounded,
                _isDark ? Colors.cyanAccent : const Color(0xFF0891B2),
              ),
            ),
          ],
        ),
        const SizedBox(height: 24),

        // Payouts History
        Text(
          'Historial de Retiros',
          style: GoogleFonts.outfit(fontSize: 18, fontWeight: FontWeight.w800, color: _textColor),
        ),
        const SizedBox(height: 12),

        if (payouts.isEmpty)
          Container(
            padding: const EdgeInsets.all(24),
            decoration: BoxDecoration(
              color: _cardColor,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: _borderColor),
            ),
            child: Center(
              child: Text(
                'Aún no has solicitado retiros.',
                style: GoogleFonts.outfit(color: _mutedTextColor, fontSize: 13),
              ),
            ),
          )
        else
          ...payouts.map(
            (p) {
              final isPending = p.status == 'pending';
              final isRejected = p.status == 'rejected';
              final isCompleted = p.status == 'completed' || p.status == 'approved';

              final Color badgeBg = isPending
                  ? Colors.amber.withOpacity(0.15)
                  : (isCompleted ? const Color(0xFF10B981).withOpacity(0.15) : Colors.redAccent.withOpacity(0.15));
              final Color badgeFg = isPending
                  ? (_isDark ? Colors.amberAccent : const Color(0xFFB45309))
                  : (isCompleted ? const Color(0xFF10B981) : Colors.redAccent);
              final String badgeText = isPending
                  ? 'Pendiente'
                  : (isCompleted ? 'Liquidado' : 'Rechazado');

              return Container(
                margin: const EdgeInsets.only(bottom: 10),
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: _cardColor,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(
                    color: isPending ? Colors.amber.withOpacity(0.35) : _borderColor,
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                p.merchantName ?? 'Comercio',
                                style: GoogleFonts.outfit(
                                  fontSize: 14,
                                  fontWeight: FontWeight.w800,
                                  color: _textColor,
                                ),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                              const SizedBox(height: 3),
                              Text(
                                '${p.method.toUpperCase()} • ${p.destinationDetails}',
                                style: GoogleFonts.outfit(fontSize: 11, color: _mutedTextColor),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 8),
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: [
                            Text(
                              '-${_dolarApi.formatUsdWithBs(p.amount)}',
                              style: GoogleFonts.outfit(fontSize: 13, fontWeight: FontWeight.w800, color: _textColor),
                            ),
                            const SizedBox(height: 4),
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                              decoration: BoxDecoration(
                                color: badgeBg,
                                borderRadius: BorderRadius.circular(8),
                              ),
                              child: Text(
                                badgeText,
                                style: GoogleFonts.outfit(
                                  fontSize: 10,
                                  fontWeight: FontWeight.w700,
                                  color: badgeFg,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                    if (isCompleted && (p.referenceCode?.isNotEmpty ?? false)) ...[
                      const SizedBox(height: 8),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                        decoration: BoxDecoration(
                          color: _innerBgColor,
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Row(
                          children: [
                            const Icon(Icons.receipt_long_rounded, size: 14, color: Color(0xFF10B981)),
                            const SizedBox(width: 6),
                            Text(
                              'Ref. Bancaria: ${p.referenceCode}',
                              style: GoogleFonts.outfit(
                                fontSize: 11,
                                color: const Color(0xFF10B981),
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                    if (isRejected && (p.rejectionReason?.isNotEmpty ?? false)) ...[
                      const SizedBox(height: 8),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                        decoration: BoxDecoration(
                          color: Colors.redAccent.withOpacity(0.1),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Row(
                          children: [
                            const Icon(Icons.info_outline_rounded, size: 14, color: Colors.redAccent),
                            const SizedBox(width: 6),
                            Expanded(
                              child: Text(
                                'Motivo: ${p.rejectionReason}',
                                style: GoogleFonts.outfit(
                                  fontSize: 11,
                                  color: Colors.redAccent,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ],
                ),
              );
            },
          ),
      ],
    ),
  );
}

  Widget _buildMetricCard(String title, String value, IconData icon, Color color) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: _cardColor,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: _borderColor),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, color: color, size: 22),
          const SizedBox(height: 10),
          Text(
            value,
            style: GoogleFonts.outfit(fontSize: 15, fontWeight: FontWeight.w800, color: _textColor),
          ),
          Text(
            title,
            style: GoogleFonts.outfit(fontSize: 12, color: _mutedTextColor),
          ),
        ],
      ),
    );
  }

  Widget _buildProfileVerificationCard(RiderUser rider) {
    final isVerified = rider.isCertified && rider.verificationStatus == 'verified';
    final isRejected = rider.verificationStatus == 'rejected';
    final accentColor = isVerified
        ? const Color(0xFF10B981)
        : isRejected
            ? const Color(0xFFEF4444)
            : const Color(0xFFF59E0B);
    final icon = isVerified
        ? Icons.verified_user_rounded
        : isRejected
            ? Icons.gpp_bad_rounded
            : Icons.hourglass_top_rounded;
    final statusTitle = isVerified
        ? 'Identidad Verificada'
        : isRejected
            ? 'Documentos Rechazados'
            : 'Verificación en Revisión';
    final statusSubtitle = isVerified
        ? 'Tu cuenta está certificada y lista para recibir pedidos.'
        : isRejected
            ? (rider.verificationNotes != null && rider.verificationNotes!.trim().isNotEmpty
                ? 'Motivo: ${rider.verificationNotes!.trim()}'
                : 'Tus documentos no pudieron ser validados. Súbelos nuevamente para activar tu cuenta.')
            : 'Nuestro equipo está validando tu cédula y selfie antes de habilitar los pedidos.';

    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: _cardColor,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: accentColor.withOpacity(0.45)),
        boxShadow: [
          BoxShadow(
            color: accentColor.withOpacity(_isDark ? 0.08 : 0.06),
            blurRadius: 12,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: accentColor.withOpacity(0.16),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(icon, color: accentColor, size: 22),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Estado de Verificación (KYC)',
                      style: GoogleFonts.outfit(fontSize: 12, color: _mutedTextColor),
                    ),
                    Text(
                      statusTitle,
                      style: GoogleFonts.outfit(
                        fontSize: 16,
                        fontWeight: FontWeight.w800,
                        color: accentColor,
                      ),
                    ),
                  ],
                ),
              ),
              if (rider.verificationScore != null)
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  decoration: BoxDecoration(
                    color: accentColor.withOpacity(0.14),
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Text(
                    'IA ${rider.verificationScore}%',
                    style: GoogleFonts.outfit(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      color: accentColor,
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 12),
          Text(
            statusSubtitle,
            style: GoogleFonts.outfit(
              fontSize: 13,
              height: 1.4,
              color: isRejected ? _textColor : _mutedTextColor,
            ),
          ),
          if (!isVerified) ...[
            const SizedBox(height: 14),
            Row(
              children: [
                if (isRejected)
                  Expanded(
                    child: ElevatedButton.icon(
                      onPressed: () => _showResubmitDocumentsSheet(context),
                      icon: const Icon(Icons.upload_file_rounded, size: 18),
                      label: Text(
                        'Subir documentos',
                        style: GoogleFonts.outfit(fontWeight: FontWeight.w700),
                      ),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: accentColor,
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                      ),
                    ),
                  ),
                if (isRejected) const SizedBox(width: 10),
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: () async {
                      await widget.sessionService.refreshRiderVerificationStatus();
                      if (!mounted) return;
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(content: Text('Estado de verificación actualizado')),
                      );
                    },
                    icon: Icon(Icons.refresh_rounded, size: 18, color: _textColor),
                    label: Text(
                      'Actualizar estado',
                      style: GoogleFonts.outfit(fontWeight: FontWeight.w600, color: _textColor),
                    ),
                    style: OutlinedButton.styleFrom(
                      side: BorderSide(color: _borderColor),
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildProfileTab(RiderUser? rider) {
    return ListView(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
      children: [
        Center(
          child: Column(
            children: [
              Stack(
                children: [
                  CircleAvatar(
                    radius: 46,
                    backgroundColor: AppTheme.primary.withOpacity(0.15),
                    backgroundImage: _getAvatarProvider(rider?.avatarUrl),
                    child: (rider?.avatarUrl == null || rider!.avatarUrl!.isEmpty)
                        ? const Icon(Icons.person_rounded, size: 54, color: AppTheme.primary)
                        : null,
                  ),
                  Positioned(
                    bottom: 0,
                    right: 0,
                    child: GestureDetector(
                      onTap: () {
                        if (rider != null) _showAvatarPickerModal(context, rider);
                      },
                      child: Container(
                        padding: const EdgeInsets.all(6),
                        decoration: const BoxDecoration(
                          color: AppTheme.primary,
                          shape: BoxShape.circle,
                        ),
                        child: const Icon(Icons.camera_alt_rounded, size: 16, color: Colors.white),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Text(
                rider?.name ?? 'Repartidor',
                style: GoogleFonts.outfit(fontSize: 20, fontWeight: FontWeight.w800, color: _textColor),
              ),
              Text(
                rider?.email ?? 'repartidor@pidetelo.app',
                style: GoogleFonts.outfit(fontSize: 13, color: _mutedTextColor),
              ),
            ],
          ),
        ),
        const SizedBox(height: 24),

        if (rider != null) ...[
          _buildProfileVerificationCard(rider),
          const SizedBox(height: 16),
        ],

        // Rating & Reviews Summary Card
        Container(
          padding: const EdgeInsets.all(18),
          decoration: BoxDecoration(
            gradient: LinearGradient(
              colors: [
                const Color(0xFFF59E0B).withOpacity(_isDark ? 0.15 : 0.12),
                _cardColor,
              ],
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
            ),
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: const Color(0xFFF59E0B).withOpacity(0.35)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.all(8),
                        decoration: BoxDecoration(
                          color: const Color(0xFFF59E0B).withOpacity(0.2),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: const Icon(Icons.star_rounded, color: Color(0xFFF59E0B), size: 24),
                      ),
                      const SizedBox(width: 12),
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Calificación del Repartidor',
                            style: GoogleFonts.outfit(fontSize: 12, color: _mutedTextColor),
                          ),
                          Row(
                            children: [
                              Text(
                                (rider?.rating ?? 5.0).toStringAsFixed(1),
                                style: GoogleFonts.outfit(
                                  fontSize: 22,
                                  fontWeight: FontWeight.w900,
                                  color: _textColor,
                                ),
                              ),
                              const SizedBox(width: 6),
                              Row(
                                children: List.generate(5, (idx) {
                                  final star = idx + 1;
                                  final r = rider?.rating ?? 5.0;
                                  return Icon(
                                    star <= r ? Icons.star_rounded : Icons.star_outline_rounded,
                                    color: const Color(0xFFF59E0B),
                                    size: 16,
                                  );
                                }),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ],
                  ),
                ],
              ),
              const SizedBox(height: 14),
              SizedBox(
                width: double.infinity,
                child: ElevatedButton.icon(
                  onPressed: () {
                    if (rider != null) _showRiderReviewsModal(context, rider.id);
                  },
                  icon: const Icon(Icons.rate_review_outlined, size: 16),
                  label: Text(
                    'Ver Opiniones y Comentarios',
                    style: GoogleFonts.outfit(fontSize: 13, fontWeight: FontWeight.w800),
                  ),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFFF59E0B),
                    foregroundColor: const Color(0xFF0F172A),
                    padding: const EdgeInsets.symmetric(vertical: 11),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),

        // Vehicle info card
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: _cardColor,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: _borderColor),
          ),
          child: Column(
            children: [
              _buildProfileRow('Vehículo', rider?.vehicleType ?? 'Moto'),
              Divider(color: _borderColor, height: 16),
              _buildProfileRow('Modelo', rider?.vehicleModel ?? 'Empire Keeway 150'),
              Divider(color: _borderColor, height: 16),
              _buildProfileRow('Placa', rider?.vehiclePlate ?? 'AC-1234'),
              Divider(color: _borderColor, height: 16),
              _buildProfileRow('Cédula de Identidad', rider?.nationalId ?? 'V-26.123.456'),
              Divider(color: _borderColor, height: 16),
              _buildProfileRow('Teléfono Móvil', rider?.phone ?? '+58 412 1234567'),
            ],
          ),
        ),
        const SizedBox(height: 28),

        // Logout Button
        ElevatedButton.icon(
          onPressed: () async {
            _locationService.stopTracking();
            await widget.sessionService.logout();
            if (!mounted) return;
            Navigator.of(context).pushAndRemoveUntil(
              MaterialPageRoute(
                builder: (_) => RiderLoginScreen(sessionService: widget.sessionService),
              ),
              (route) => false,
            );
          },
          icon: const Icon(Icons.logout_rounded, size: 18),
          label: Text('Cerrar Sesión', style: GoogleFonts.outfit(fontWeight: FontWeight.w700)),
          style: ElevatedButton.styleFrom(
            backgroundColor: _cardColor,
            foregroundColor: Colors.redAccent,
            padding: const EdgeInsets.symmetric(vertical: 14),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(16),
              side: const BorderSide(color: Colors.redAccent, width: 1.2),
            ),
          ),
        ),
        const SizedBox(height: 12),

        // Delete Account Button (Danger Zone)
        ElevatedButton.icon(
          onPressed: _deleteAccount,
          icon: const Icon(Icons.delete_forever_rounded, size: 18),
          label: Text('Eliminar Cuenta', style: GoogleFonts.outfit(fontWeight: FontWeight.w700)),
          style: ElevatedButton.styleFrom(
            backgroundColor: _isDark ? const Color(0xFF450A0A) : const Color(0xFFFEF2F2),
            foregroundColor: _isDark ? const Color(0xFFFCA5A5) : const Color(0xFFDC2626),
            padding: const EdgeInsets.symmetric(vertical: 14),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(16),
              side: const BorderSide(color: Color(0xFFEF4444), width: 1.2),
            ),
          ),
        ),
        const SizedBox(height: 16),
        Center(
          child: Text(
            'Pídetelo Rider v1.1.22 (25)',
            style: GoogleFonts.outfit(
              fontSize: 11,
              color: _isDark ? Colors.white38 : const Color(0xFF94A3B8),
              fontWeight: FontWeight.w500,
            ),
          ),
        ),
      ],
    );
  }

  Future<void> _deleteAccount() async {
    final hasSession = Supabase.instance.client.auth.currentSession != null;
    final pwdController = TextEditingController();

    final confirm = await showDialog<bool>(
      context: context,
      builder: (dCtx) => AlertDialog(
        backgroundColor: const Color(0xFF1E293B),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: Row(
          children: [
            const Icon(Icons.warning_amber_rounded, color: Color(0xFFEF4444)),
            const SizedBox(width: 8),
            Text('Eliminar Cuenta', style: GoogleFonts.outfit(color: Colors.white, fontWeight: FontWeight.w800)),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Esta acción es definitiva e irreversible. Se eliminarán permanentemente tu cuenta de acceso, perfil de repartidor, documentos cargados y tokens de notificaciones. (Los registros contables mínimos de despachos ya completados podrán conservarse únicamente por obligación legal/fiscal).\n\n¿Deseas eliminar tu cuenta ahora?',
              style: GoogleFonts.outfit(color: const Color(0xFFCBD5E1), fontSize: 13, height: 1.4),
            ),
            if (!hasSession) ...[
              const SizedBox(height: 14),
              TextField(
                controller: pwdController,
                obscureText: true,
                style: const TextStyle(color: Colors.white, fontSize: 13.5),
                decoration: InputDecoration(
                  labelText: 'Confirma tu contraseña',
                  labelStyle: const TextStyle(color: Color(0xFF94A3B8)),
                  filled: true,
                  fillColor: const Color(0xFF0F172A),
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                ),
              ),
            ],
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dCtx, false),
            child: const Text('Cancelar', style: TextStyle(color: Color(0xFF94A3B8))),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(dCtx, true),
            style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFFEF4444)),
            child: const Text('Sí, Eliminar Cuenta', style: TextStyle(color: Colors.white)),
          ),
        ],
      ),
    );

    final pwdText = pwdController.text.trim();
    pwdController.dispose();

    if (confirm != true || !mounted) return;

    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => PopScope(
        canPop: false,
        child: AlertDialog(
          backgroundColor: const Color(0xFF1E293B),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
          content: Row(
            children: [
              const CircularProgressIndicator(color: Color(0xFFEF4444)),
              const SizedBox(width: 16),
              Expanded(
                child: Text(
                  'Eliminando cuenta de repartidor...',
                  style: GoogleFonts.outfit(color: Colors.white, fontSize: 14, fontWeight: FontWeight.w600),
                ),
              ),
            ],
          ),
        ),
      ),
    );

    _locationService.stopTracking();

    final result = await widget.sessionService.deleteAccount(
      password: pwdText.isNotEmpty ? pwdText : null,
    );

    if (!mounted) return;
    Navigator.of(context, rootNavigator: true).pop();

    if (result.success) {
      await showDialog<void>(
        context: context,
        barrierDismissible: false,
        builder: (sCtx) => AlertDialog(
          backgroundColor: const Color(0xFF1E293B),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
          title: Row(
            children: [
              const Icon(Icons.check_circle_rounded, color: Color(0xFF10B981)),
              const SizedBox(width: 8),
              Text('Cuenta Eliminada', style: GoogleFonts.outfit(color: Colors.white, fontWeight: FontWeight.w800)),
            ],
          ),
          content: Text(
            result.message,
            style: GoogleFonts.outfit(color: const Color(0xFFCBD5E1), fontSize: 13.5, height: 1.4),
          ),
          actions: [
            ElevatedButton(
              onPressed: () => Navigator.pop(sCtx),
              style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF10B981)),
              child: const Text('Entendido', style: TextStyle(color: Colors.white)),
            ),
          ],
        ),
      );
      if (!mounted) return;
      Navigator.of(context).pushAndRemoveUntil(
        MaterialPageRoute(
          builder: (_) => RiderLoginScreen(sessionService: widget.sessionService),
        ),
        (route) => false,
      );
    } else {
      final readable = result.message == 'NEED_PASSWORD'
          ? 'Tu sesión expiró. Vuelve a iniciar sesión o solicita la eliminación en pidetelo.app/legal/eliminar-cuenta.'
          : result.message;
      await showDialog<void>(
        context: context,
        builder: (eCtx) => AlertDialog(
          backgroundColor: const Color(0xFF1E293B),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
          title: Row(
            children: [
              const Icon(Icons.error_outline_rounded, color: Color(0xFFEF4444)),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'No se pudo eliminar',
                  style: GoogleFonts.outfit(color: Colors.white, fontWeight: FontWeight.w800),
                ),
              ),
            ],
          ),
          content: Text(
            readable,
            style: GoogleFonts.outfit(color: const Color(0xFFCBD5E1), fontSize: 13.5, height: 1.4),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(eCtx),
              child: const Text('Cerrar', style: TextStyle(color: Color(0xFF94A3B8))),
            ),
          ],
        ),
      );
    }
  }

  Widget _buildProfileRow(String label, String value) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(label, style: GoogleFonts.outfit(fontSize: 13, color: _mutedTextColor)),
        Text(value, style: GoogleFonts.outfit(fontSize: 13, fontWeight: FontWeight.w700, color: _textColor)),
      ],
    );
  }

  void _showRiderReviewsModal(BuildContext context, String riderId) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: const Color(0xFF0F172A),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) {
        return DraggableScrollableSheet(
          initialChildSize: 0.75,
          minChildSize: 0.4,
          maxChildSize: 0.95,
          expand: false,
          builder: (_, scrollController) {
            return FutureBuilder<Map<String, dynamic>>(
              future: _riderService.getRiderReviews(riderId),
              builder: (context, snapshot) {
                if (snapshot.connectionState == ConnectionState.waiting) {
                  return const Center(
                    child: CircularProgressIndicator(color: Color(0xFFF59E0B)),
                  );
                }

                final data = snapshot.data ?? {};
                final reviews = (data['reviews'] as List<dynamic>?) ?? [];
                final avg = (data['averageRating'] as num?)?.toDouble() ?? 5.0;
                final total = (data['totalReviews'] as int?) ?? reviews.length;

                return Column(
                  children: [
                    Container(
                      margin: const EdgeInsets.only(top: 12, bottom: 8),
                      width: 40,
                      height: 4,
                      decoration: BoxDecoration(
                        color: Colors.white24,
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Valoraciones de Clientes',
                                style: GoogleFonts.outfit(
                                  fontSize: 18,
                                  fontWeight: FontWeight.w800,
                                  color: Colors.white,
                                ),
                              ),
                              Text(
                                '$total valoraciones recibidas',
                                style: GoogleFonts.outfit(
                                  fontSize: 12,
                                  color: const Color(0xFF94A3B8),
                                ),
                              ),
                            ],
                          ),
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                            decoration: BoxDecoration(
                              color: const Color(0xFFF59E0B).withOpacity(0.2),
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(color: const Color(0xFFF59E0B).withOpacity(0.4)),
                            ),
                            child: Row(
                              children: [
                                const Icon(Icons.star_rounded, color: Color(0xFFF59E0B), size: 18),
                                const SizedBox(width: 4),
                                Text(
                                  avg.toStringAsFixed(1),
                                  style: GoogleFonts.outfit(
                                    fontWeight: FontWeight.w900,
                                    color: Colors.white,
                                    fontSize: 14,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                    const Divider(color: Color(0xFF1E293B), height: 1),
                    Expanded(
                      child: reviews.isEmpty
                          ? Center(
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  const Icon(Icons.star_border_rounded, size: 54, color: Color(0xFF64748B)),
                                  const SizedBox(height: 12),
                                  Text(
                                    'Aún no tienes valoraciones registradas',
                                    style: GoogleFonts.outfit(
                                      color: const Color(0xFF94A3B8),
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ],
                              ),
                            )
                          : ListView.separated(
                              controller: scrollController,
                              padding: const EdgeInsets.all(16),
                              itemCount: reviews.length,
                              separatorBuilder: (_, __) => const SizedBox(height: 12),
                              itemBuilder: (context, i) {
                                final r = reviews[i];
                                final rating = (r['rating'] as num?)?.toInt() ?? 5;
                                final comment = (r['comment'] as String?) ?? '';
                                final orderNumber = (r['orderNumber'] as String?) ?? '';
                                final createdAt = (r['createdAt'] as String?) ?? '';

                                return Container(
                                  padding: const EdgeInsets.all(14),
                                  decoration: BoxDecoration(
                                    color: const Color(0xFF1E293B),
                                    borderRadius: BorderRadius.circular(16),
                                    border: Border.all(color: const Color(0xFF334155)),
                                  ),
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Row(
                                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                        children: [
                                          Row(
                                            children: List.generate(5, (starIdx) {
                                              return Icon(
                                                starIdx < rating
                                                    ? Icons.star_rounded
                                                    : Icons.star_outline_rounded,
                                                color: const Color(0xFFF59E0B),
                                                size: 16,
                                              );
                                            }),
                                          ),
                                          if (orderNumber.isNotEmpty)
                                            Text(
                                              orderNumber,
                                              style: GoogleFonts.outfit(
                                                fontSize: 11,
                                                fontWeight: FontWeight.w700,
                                                color: const Color(0xFF64748B),
                                              ),
                                            ),
                                        ],
                                      ),
                                      if (comment.isNotEmpty) ...[
                                        const SizedBox(height: 8),
                                        Text(
                                          '"$comment"',
                                          style: GoogleFonts.outfit(
                                            fontSize: 13,
                                            fontStyle: FontStyle.italic,
                                            color: Colors.white,
                                          ),
                                        ),
                                      ],
                                      if (createdAt.isNotEmpty) ...[
                                        const SizedBox(height: 6),
                                        Text(
                                          createdAt.length > 10 ? createdAt.substring(0, 10) : createdAt,
                                          style: GoogleFonts.outfit(
                                            fontSize: 10,
                                            color: const Color(0xFF64748B),
                                          ),
                                        ),
                                      ],
                                    ],
                                  ),
                                );
                              },
                            ),
                    ),
                  ],
                );
              },
            );
          },
        );
      },
    );
  }
}
