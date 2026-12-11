import { Component, Input, Output, EventEmitter, inject, signal, computed } from '@angular/core';
import { CommonModule } from '@angular/common';
import { FormsModule } from '@angular/forms';
import { Rider } from '../../merchant-admin.component';
import { I18nService } from '../../../../core/services/i18n.service';
import { IconComponent } from '../../../../shared/components/icon.component';
import { RiderWithdrawal } from '../../../../core/models/rider-withdrawal.model';

export interface RiderReportSummary {
  riderId: string;
  riderName: string;
  riderPhone: string;
  vehiclePlate: string;
  vehicleType: string;
  isIndependent: boolean;
  totalDeliveries: number;
  totalDeliveryFees: number;
  totalDeliveryFeesBs: number;
  totalPaidUsd: number;
  totalPaidBs: number;
  pendingWithdrawalsUsd: number;
  debtUsd: number;
  debtBs: number;
  paymentStatus: 'none' | 'paid' | 'partial' | 'unpaid';
  walletBalance: number;
  nationalId?: string;
  paymentAccounts: any[];
  deliveredOrders: any[];
}

@Component({
  selector: 'app-merchant-riders-tab',
  standalone: true,
  imports: [CommonModule, FormsModule, IconComponent],
  templateUrl: './merchant-riders-tab.component.html'
})
export class MerchantRidersTabComponent {
  readonly i18n = inject(I18nService);

  @Input() riders: Rider[] = []; // Flota Propia de la Sede
  @Input() networkRiders: Rider[] = []; // Red Libre / Repartidores Independientes de Pídetelo
  @Input() orders: any[] = []; // Historial de órdenes para auditoría
  @Input() withdrawals: RiderWithdrawal[] = [];
  @Input() selectedBranchName?: string;
  @Input() bcvRate: number = 45.50;
  @Input() payoutPolicy: any = {
    mode: 'WEEKLY',
    payoutDayOfWeek: 1,
    payoutHour: '20:00',
    minWithdrawalAmount: 5.0,
    paymentMethod: 'PAGO_MOVIL',
    payoutNotes: 'Liquidación semanal directa por Pago Móvil todos los Lunes.',
    emailNotifications: true
  };
  @Input() tenantId?: string;

  @Output() newRider = new EventEmitter<void>();
  @Output() deleteRider = new EventEmitter<Rider>();
  @Output() locateRider = new EventEmitter<Rider>();
  @Output() openPolicyConfig = new EventEmitter<void>();
  @Output() updatePayoutPolicy = new EventEmitter<any>();
  @Output() sendEmailReminder = new EventEmitter<any>();
  @Output() processWithdrawal = new EventEmitter<{
    withdrawal: RiderWithdrawal;
    status: 'completed' | 'rejected';
    referenceCode?: string;
    rejectionReason?: string;
  }>();
  @Output() registerDirectPayout = new EventEmitter<{
    riderId: string;
    riderName: string;
    riderPhone: string;
    amount: number;
    amountBs: number;
    referenceCode: string;
    notes?: string;
  }>();
  @Output() viewOrderDetail = new EventEmitter<any>();

  readonly activeSubTab = signal<'fleet' | 'network' | 'deliveries_report' | 'withdrawals'>('fleet');
  readonly selectedRiderFilter = signal<string>('all');
  readonly reportStatusFilter = signal<'all' | 'with_deliveries' | 'unpaid' | 'paid'>('all');
  readonly selectedRiderForModal = signal<RiderReportSummary | null>(null);
  readonly selectedRiderForDirectPay = signal<RiderReportSummary | null>(null);
  readonly directPayAmountInput = signal<number>(0);
  readonly directPayRefInput = signal<string>('');
  readonly directPayNotesInput = signal<string>('');
  readonly selectedWithdrawalForPay = signal<RiderWithdrawal | null>(null);
  readonly paymentRefCodeInput = signal<string>('');
  readonly isRejectModalOpen = signal(false);
  readonly selectedWithdrawalForReject = signal<RiderWithdrawal | null>(null);
  readonly rejectionReasonInput = signal<string>('');

  // --- POLÍTICA DE LIQUIDACIÓN ---
  readonly isPolicyModalOpen = signal(false);
  readonly isSendingEmailReminder = signal(false);
  readonly emailReminderSuccess = signal(false);
  policyForm: any = {
    mode: 'WEEKLY',
    payoutDayOfWeek: 1,
    payoutHour: '20:00',
    minWithdrawalAmount: 5.0,
    paymentMethod: 'PAGO_MOVIL',
    payoutNotes: '',
    emailNotifications: true
  };

  get pendingWithdrawalsCount(): number {
    return this.withdrawals.filter(w => w.status === 'pending').length;
  }

  // --- REPORTE DE ENTREGAS Y AUDITORÍA ---
  get deliveredOrders(): any[] {
    return (this.orders || []).filter(o => o.status === 'delivered' && o.driverId);
  }

  hasHistoricalRate(o: any): boolean {
    if (Number(o?.exchangeRate) > 0) return true;
    if (Number(o?.deliveryFeeBs) > 0 && Number(o?.deliveryFee) > 0) return true;
    if (Number(o?.totalBs) > 0 && Number(o?.total) > 0) return true;
    return false;
  }

  getOrderRate(o: any): number {
    const r = Number(o?.exchangeRate);
    if (r > 0) return r;
    const dBs = Number(o?.deliveryFeeBs);
    const dUsd = Number(o?.deliveryFee);
    if (dBs > 0 && dUsd > 0) return Number((dBs / dUsd).toFixed(2));
    const tBs = Number(o?.totalBs);
    const tUsd = Number(o?.total);
    if (tBs > 0 && tUsd > 0) return Number((tBs / tUsd).toFixed(2));
    return this.bcvRate;
  }

  getOrderFeeBs(o: any): number {
    const frozenBs = Number(o?.deliveryFeeBs);
    if (frozenBs > 0) return Number(frozenBs.toFixed(2));
    return Number(((Number(o?.deliveryFee) || 0) * this.getOrderRate(o)).toFixed(2));
  }

  get riderReportSummaries(): RiderReportSummary[] {
    const map = new Map<string, RiderReportSummary>();

    // 1. Registrar primero todos los riders conocidos (propios y de red)
    const allKnownRiders = [...(this.riders || []), ...(this.networkRiders || [])];
    allKnownRiders.forEach(r => {
      if (!map.has(r.id)) {
        map.set(r.id, {
          riderId: r.id,
          riderName: r.name,
          riderPhone: r.phone,
          vehiclePlate: r.vehiclePlate || 'S/P',
          vehicleType: r.vehicleType || 'moto',
          isIndependent: !!r.isIndependent,
          totalDeliveries: 0,
          totalDeliveryFees: 0,
          totalDeliveryFeesBs: 0,
          totalPaidUsd: 0,
          totalPaidBs: 0,
          pendingWithdrawalsUsd: 0,
          debtUsd: 0,
          debtBs: 0,
          paymentStatus: 'none',
          walletBalance: r.walletBalance || 0,
          nationalId: r.nationalId,
          paymentAccounts: Array.isArray(r.paymentAccounts) ? [...r.paymentAccounts] : [],
          deliveredOrders: []
        });
      }
    });

    // 2. Asociar órdenes entregadas (usando tasa y monto histórico de cada pedido)
    this.deliveredOrders.forEach(o => {
      const dId = o.driverId;
      if (!dId) return;

      let entry = map.get(dId);
      if (!entry) {
        entry = {
          riderId: dId,
          riderName: o.driverName || 'Repartidor',
          riderPhone: o.driverPhone || 'N/D',
          vehiclePlate: o.driverPlate || 'S/P',
          vehicleType: o.driverVehicle || 'moto',
          isIndependent: true,
          totalDeliveries: 0,
          totalDeliveryFees: 0,
          totalDeliveryFeesBs: 0,
          totalPaidUsd: 0,
          totalPaidBs: 0,
          pendingWithdrawalsUsd: 0,
          debtUsd: 0,
          debtBs: 0,
          paymentStatus: 'none',
          walletBalance: 0,
          nationalId: undefined,
          paymentAccounts: [],
          deliveredOrders: []
        };
        map.set(dId, entry);
      }

      entry.totalDeliveries += 1;
      entry.totalDeliveryFees = Number((entry.totalDeliveryFees + Number(o.deliveryFee || 0)).toFixed(2));
      entry.totalDeliveryFeesBs = Number((entry.totalDeliveryFeesBs + this.getOrderFeeBs(o)).toFixed(2));
      entry.deliveredOrders.push(o);
    });

    // 3. Asociar pagos completados y solicitudes pendientes por este comercio
    (this.withdrawals || []).forEach(w => {
      if (!w.riderId) return;
      let entry = map.get(w.riderId);
      if (!entry) {
        entry = {
          riderId: w.riderId,
          riderName: w.riderName || 'Repartidor',
          riderPhone: w.riderPhone || 'N/D',
          vehiclePlate: 'S/P',
          vehicleType: 'moto',
          isIndependent: true,
          totalDeliveries: 0,
          totalDeliveryFees: 0,
          totalDeliveryFeesBs: 0,
          totalPaidUsd: 0,
          totalPaidBs: 0,
          pendingWithdrawalsUsd: 0,
          debtUsd: 0,
          debtBs: 0,
          paymentStatus: 'none',
          walletBalance: 0,
          nationalId: undefined,
          paymentAccounts: [],
          deliveredOrders: []
        };
        map.set(w.riderId, entry);
      }

      if (w.paymentAccount && (w.paymentAccount.phone || w.paymentAccount.accountNumber || w.paymentAccount.bank)) {
        const exists = entry.paymentAccounts.some(a =>
          (a.accountNumber && a.accountNumber === w.paymentAccount.accountNumber) ||
          (a.phone && a.phone === w.paymentAccount.phone)
        );
        if (!exists) {
          entry.paymentAccounts.push({
            type: w.accountType || w.paymentAccount.type || 'pago_movil',
            bank: w.paymentAccount.bank || 'Pago Móvil',
            accountNumber: w.paymentAccount.accountNumber || w.paymentAccount.phone || '',
            phone: w.paymentAccount.phone || w.paymentAccount.accountNumber || '',
            holderName: w.paymentAccount.holderName || w.riderName || entry.riderName,
            nationalId: w.paymentAccount.nationalId || entry.nationalId || ''
          });
        }
      }

      if (w.status === 'completed') {
        const amt = Number(w.amount || 0);
        const amtBs = Number(w.amountBs) > 0 ? Number(w.amountBs) : Number((amt * this.bcvRate).toFixed(2));
        entry.totalPaidUsd = Number((entry.totalPaidUsd + amt).toFixed(2));
        entry.totalPaidBs = Number((entry.totalPaidBs + amtBs).toFixed(2));
      } else if (w.status === 'pending') {
        entry.pendingWithdrawalsUsd = Number((entry.pendingWithdrawalsUsd + Number(w.amount || 0)).toFixed(2));
      }
    });

    // 4. Calcular deuda pendiente y estado de pago
    map.forEach(entry => {
      entry.debtUsd = Number(Math.max(0, entry.totalDeliveryFees - entry.totalPaidUsd).toFixed(2));
      if (entry.debtUsd <= 0.009) {
        entry.debtUsd = 0;
        entry.debtBs = 0;
      } else if (entry.totalPaidUsd <= 0) {
        entry.debtBs = entry.totalDeliveryFeesBs;
      } else {
        const diffBs = Number((entry.totalDeliveryFeesBs - entry.totalPaidBs).toFixed(2));
        entry.debtBs = diffBs > 0 ? diffBs : Number((entry.debtUsd * this.bcvRate).toFixed(2));
      }

      if (entry.totalDeliveries === 0 && entry.totalPaidUsd === 0) {
        entry.paymentStatus = 'none';
      } else if (entry.debtUsd <= 0.009) {
        entry.paymentStatus = 'paid';
      } else if (entry.totalPaidUsd > 0) {
        entry.paymentStatus = 'partial';
      } else {
        entry.paymentStatus = 'unpaid';
      }
    });

    return Array.from(map.values()).sort((a, b) => {
      if (b.debtUsd !== a.debtUsd) return b.debtUsd - a.debtUsd;
      return b.totalDeliveries - a.totalDeliveries;
    });
  }

  get filteredRiderReportSummaries(): RiderReportSummary[] {
    const list = this.riderReportSummaries;
    switch (this.reportStatusFilter()) {
      case 'with_deliveries':
        return list.filter(r => r.totalDeliveries > 0 || r.totalPaidUsd > 0);
      case 'unpaid':
        return list.filter(r => r.debtUsd > 0.009);
      case 'paid':
        return list.filter(r => r.paymentStatus === 'paid');
      default:
        return list;
    }
  }

  get ridersWithDeliveriesCount(): number {
    return this.riderReportSummaries.filter(r => r.totalDeliveries > 0 || r.totalPaidUsd > 0).length;
  }

  get unpaidRidersCount(): number {
    return this.riderReportSummaries.filter(r => r.debtUsd > 0.009).length;
  }

  get paidRidersCount(): number {
    return this.riderReportSummaries.filter(r => r.paymentStatus === 'paid').length;
  }

  get filteredDeliveredOrders(): any[] {
    const filterId = this.selectedRiderFilter();
    if (filterId === 'all') {
      return this.deliveredOrders;
    }
    return this.deliveredOrders.filter(o => o.driverId === filterId);
  }

  get totalDeliveryFeesSum(): number {
    return Number(this.deliveredOrders.reduce((acc, o) => acc + (Number(o.deliveryFee) || 0), 0).toFixed(2));
  }

  get totalDeliveryFeesBsSum(): number {
    return Number(this.deliveredOrders.reduce((acc, o) => acc + this.getOrderFeeBs(o), 0).toFixed(2));
  }

  get totalPaidUsdSum(): number {
    return Number(this.riderReportSummaries.reduce((acc, r) => acc + (r.totalPaidUsd || 0), 0).toFixed(2));
  }

  get totalDebtUsdSum(): number {
    return Number(this.riderReportSummaries.reduce((acc, r) => acc + (r.debtUsd || 0), 0).toFixed(2));
  }

  get totalDebtBsSum(): number {
    return Number(this.riderReportSummaries.reduce((acc, r) => acc + (r.debtBs || 0), 0).toFixed(2));
  }

  get totalWalletBalancesSum(): number {
    return this.totalDebtUsdSum;
  }

  openRiderDeliveriesModal(r: RiderReportSummary): void {
    this.selectedRiderForModal.set(r);
  }

  closeRiderDeliveriesModal(): void {
    this.selectedRiderForModal.set(null);
  }

  openDirectPayModal(r: RiderReportSummary): void {
    this.selectedRiderForDirectPay.set(r);
    this.directPayAmountInput.set(r.debtUsd);
    this.directPayRefInput.set('');
    this.directPayNotesInput.set(`Liquidación de ${r.totalDeliveries} entrega(s)`);
  }

  closeDirectPayModal(): void {
    this.selectedRiderForDirectPay.set(null);
    this.directPayAmountInput.set(0);
    this.directPayRefInput.set('');
    this.directPayNotesInput.set('');
  }

  getHistoricalAmountBs(r: RiderReportSummary, amountUsd: number): number {
    if (!amountUsd || amountUsd <= 0) return 0;
    if (r.debtUsd > 0 && amountUsd >= r.debtUsd && r.debtBs > 0) {
      return r.debtBs;
    }
    if (r.debtUsd > 0 && r.debtBs > 0) {
      const avgHistoricalRate = r.debtBs / r.debtUsd;
      return Number((amountUsd * avgHistoricalRate).toFixed(2));
    }
    return Number((amountUsd * this.bcvRate).toFixed(2));
  }

  confirmDirectPay(): void {
    const r = this.selectedRiderForDirectPay();
    const ref = this.directPayRefInput().trim();
    const amount = Number(this.directPayAmountInput() || 0);
    if (!r || r.paymentAccounts.length === 0 || !ref || amount <= 0) return;

    const amountBs = this.getHistoricalAmountBs(r, amount);

    this.registerDirectPayout.emit({
      riderId: r.riderId,
      riderName: r.riderName,
      riderPhone: r.riderPhone,
      amount: Number(amount.toFixed(2)),
      amountBs,
      referenceCode: ref,
      notes: this.directPayNotesInput().trim() || undefined
    });
    this.closeDirectPayModal();
    if (this.selectedRiderForModal()?.riderId === r.riderId) {
      this.closeRiderDeliveriesModal();
    }
  }

  openPayModal(w: RiderWithdrawal): void {
    this.selectedWithdrawalForPay.set(w);
    this.paymentRefCodeInput.set('');
  }

  closePayModal(): void {
    this.selectedWithdrawalForPay.set(null);
    this.paymentRefCodeInput.set('');
  }

  confirmPay(): void {
    const w = this.selectedWithdrawalForPay();
    const ref = this.paymentRefCodeInput().trim();
    if (!w || !ref) return;

    this.processWithdrawal.emit({
      withdrawal: w,
      status: 'completed',
      referenceCode: ref
    });
    this.closePayModal();
  }

  openRejectModal(w: RiderWithdrawal): void {
    this.selectedWithdrawalForReject.set(w);
    this.rejectionReasonInput.set('');
    this.isRejectModalOpen.set(true);
  }

  closeRejectModal(): void {
    this.selectedWithdrawalForReject.set(null);
    this.rejectionReasonInput.set('');
    this.isRejectModalOpen.set(false);
  }

  confirmReject(): void {
    const w = this.selectedWithdrawalForReject();
    if (!w) return;

    this.processWithdrawal.emit({
      withdrawal: w,
      status: 'rejected',
      rejectionReason: this.rejectionReasonInput().trim() || 'No procesable por el comercio'
    });
    this.closeRejectModal();
  }

  getWhatsAppRiderUrl(w: RiderWithdrawal): string {
    const phone = w.paymentAccount?.phone || w.riderPhone || '';
    const cleanPhone = phone.replace(/\D/g, '') || '584245065032';
    const text = encodeURIComponent(
      `Hola ${w.riderName}, te escribimos de ${w.merchantName} respecto a tu solicitud de retiro de $${w.amount.toFixed(2)}.`
    );
    return `https://wa.me/${cleanPhone}?text=${text}`;
  }

  // --- MÉTODOS DE POLÍTICA DE LIQUIDACIÓN ---
  formatHour12(hourStr: string): string {
    if (!hourStr) return '8:00 PM';
    const parts = hourStr.split(':');
    let h = parseInt(parts[0], 10);
    const m = parts[1] || '00';
    if (isNaN(h)) return hourStr;
    const ampm = h >= 12 ? 'PM' : 'AM';
    h = h % 12;
    if (h === 0) h = 12;
    return `${h}:${m} ${ampm}`;
  }

  generateSuggestedNote(
    mode: string = this.policyForm.mode,
    dayOfWeek: number = this.policyForm.payoutDayOfWeek,
    hour: string = this.policyForm.payoutHour,
    minAmount: number = this.policyForm.minWithdrawalAmount,
    method: string = this.policyForm.paymentMethod
  ): string {
    const days = ['', 'Lunes', 'Martes', 'Miércoles', 'Jueves', 'Viernes', 'Sábado', 'Domingo'];
    const dayName = days[dayOfWeek] || 'Lunes';
    const formattedHour = this.formatHour12(hour);
    const methodLabel = method === 'PAGO_MOVIL' ? 'Pago Móvil' :
                        method === 'TRANSFERENCIA' ? 'Transferencia Bancaria' :
                        method === 'EFECTIVO' ? 'Efectivo en Tienda' : 'Pago Móvil';

    switch (mode) {
      case 'WEEKLY':
        return `Liquidación semanal directa por ${methodLabel} todos los ${dayName} al cierre de jornada (${formattedHour}).`;
      case 'DAILY':
        return `Liquidación diaria al cierre de jornada a las ${formattedHour} por ${methodLabel}.`;
      case 'BIWEEKLY':
        return `Liquidación quincenal los días 15 y fin de mes a las ${formattedHour} por ${methodLabel}.`;
      case 'ON_DEMAND':
        return `Retiros bajo demanda disponibles a partir de $${(minAmount || 5).toFixed(2)} USD vía ${methodLabel}.`;
      default:
        return `Liquidación directa por ${methodLabel}.`;
    }
  }

  openPolicyModal(): void {
    this.openPolicyConfig.emit();
  }

  setPolicyMode(mode: 'WEEKLY' | 'DAILY' | 'BIWEEKLY' | 'ON_DEMAND'): void {
    this.policyForm.mode = mode;
    this.onPolicyFieldChange();
  }

  onPolicyFieldChange(): void {
    this.policyForm.payoutNotes = this.generateSuggestedNote(
      this.policyForm.mode,
      this.policyForm.payoutDayOfWeek,
      this.policyForm.payoutHour,
      this.policyForm.minWithdrawalAmount,
      this.policyForm.paymentMethod
    );
  }

  closePolicyModal(): void {
    this.isPolicyModalOpen.set(false);
  }

  savePolicy(): void {
    this.updatePayoutPolicy.emit(this.policyForm);
    this.closePolicyModal();
  }

  get policyModeLabel(): string {
    const m = this.payoutPolicy?.mode || 'WEEKLY';
    switch (m) {
      case 'ON_DEMAND': return 'Libre Demanda (Cuando el Rider lo solicite)';
      case 'DAILY': return `Diario al Cierre (${this.payoutPolicy?.payoutHour || '22:00'})`;
      case 'WEEKLY': {
        const days = ['', 'Lunes', 'Martes', 'Miércoles', 'Jueves', 'Viernes', 'Sábado', 'Domingo'];
        const day = days[this.payoutPolicy?.payoutDayOfWeek] || 'Lunes';
        return `Semanal los ${day}s (${this.payoutPolicy?.payoutHour || '20:00'})`;
      }
      case 'BIWEEKLY': return 'Quincenal (Días 15 y fin de mes)';
      default: return 'Semanal (Lunes)';
    }
  }

  get isTodayScheduledPayoutDay(): boolean {
    const m = this.payoutPolicy?.mode || 'WEEKLY';
    if (m === 'DAILY') return true;
    if (m === 'ON_DEMAND') return false;
    const now = new Date();
    if (m === 'WEEKLY') {
      const day = now.getDay(); // 0 = Domingo, 1 = Lunes, ..., 6 = Sabado
      const isoDay = day === 0 ? 7 : day;
      return isoDay === (this.payoutPolicy?.payoutDayOfWeek || 1);
    }
    if (m === 'BIWEEKLY') {
      const d = now.getDate();
      return d === 15 || d === 30 || d === 31 || d === 28;
    }
    return false;
  }

  get pendingScheduledPayouts(): RiderReportSummary[] {
    return this.riderReportSummaries.filter(r => r.debtUsd > 0.009);
  }

  triggerSendEmailReminder(): void {
    if (this.isSendingEmailReminder()) return;
    this.isSendingEmailReminder.set(true);
    this.emailReminderSuccess.set(false);

    const summary = {
      policy: this.payoutPolicy,
      date: new Date().toISOString(),
      ridersCount: this.pendingScheduledPayouts.length,
      totalAmountUsd: this.totalDebtUsdSum,
      totalAmountBs: this.totalDebtBsSum,
      riders: this.pendingScheduledPayouts.map(r => ({
        riderId: r.riderId,
        riderName: r.riderName,
        phone: r.riderPhone,
        totalDeliveries: r.totalDeliveries,
        amountUsd: r.debtUsd,
        amountBs: r.debtBs
      }))
    };

    this.sendEmailReminder.emit(summary);

    setTimeout(() => {
      this.isSendingEmailReminder.set(false);
      this.emailReminderSuccess.set(true);
      setTimeout(() => this.emailReminderSuccess.set(false), 5000);
    }, 1200);
  }
}
