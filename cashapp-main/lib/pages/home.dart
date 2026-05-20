import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'dart:ui';
import 'dart:convert';
import 'dart:math' as math;
import 'package:shared_preferences/shared_preferences.dart';
import '../models/transaction.dart';
import '../models/wallet.dart';
import '../helpers/supabase_helper.dart';
import '../helpers/spending_notifier.dart';
import '../widgets/report_chart_card.dart';
import '../widgets/spending_alert_dialog.dart';
import '../main.dart';
import 'package:intl/intl.dart';
import 'setting.dart';
import 'add_transaction.dart';
import 'add_wallet.dart';
import 'ai_planner.dart';

class HomePage extends StatefulWidget {
  const HomePage({super.key});

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  final List<String> _filters = ['All', 'Daily', 'Weekly', 'Monthly', 'Yearly'];
  int _selectedFilterIndex = 0;
  final List<Transaction> _transactions = [];
  final SupabaseHelper _dbHelper = SupabaseHelper();
  bool _isLoading = true;
  bool _isBalanceHidden = false;
  String _selectedWalletFilter = 'All';

  int _bottomNavIndex = 0;
  final SpendingNotifier _spendingNotifier = SpendingNotifier();
  List<Map<String, dynamic>> _budgets = [];
  DateTime? _budgetStartDate;

  @override
  void initState() {
    super.initState();
    _loadTransactions();
    _loadBudgets();
  }

  Future<void> _loadTransactions() async {
    final transactions = await _dbHelper.getTransactions();
    if (!mounted) return;
    setState(() {
      _transactions.clear();
      _transactions.addAll(transactions);
      _isLoading = false;
    });
    // Check spending alert AFTER transactions are loaded into state
    _checkSpendingAlert();
  }

  Future<void> _checkSpendingAlert() async {
    final alert = await _spendingNotifier.checkSpendingThreshold(_transactions, budgetStartDate: _budgetStartDate);
    if (alert != null && mounted) {
      // Small delay to let the UI settle
      await Future.delayed(const Duration(milliseconds: 500));
      if (!mounted) return;
      SpendingAlertDialog.show(
        context,
        alert,
        onGoToPlanner: () {
          setState(() => _bottomNavIndex = 3); // Navigate to AI Planner tab
        },
      );
    }
  }

  void _showNotificationPanel() {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final currency = currencyNotifier.value;
    final rate = exchangeRates[currency] ?? 1.0;

    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (ctx) => ValueListenableBuilder<List<SpendingAlert>>(
        valueListenable: _spendingNotifier.notifications,
        builder: (ctx, alerts, _) => Container(
          constraints: BoxConstraints(maxHeight: MediaQuery.of(context).size.height * 0.72),
          decoration: BoxDecoration(
            color: isDark ? const Color(0xFF1E1E2E) : Colors.white,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                margin: const EdgeInsets.only(top: 12),
                width: 40, height: 4,
                decoration: BoxDecoration(color: Colors.grey[400], borderRadius: BorderRadius.circular(2)),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 16, 12, 8),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text('Notifikasi Budget',
                        style: TextStyle(
                            color: isDark ? Colors.white : const Color(0xFF0F172A),
                            fontSize: 20, fontWeight: FontWeight.bold)),
                    Row(
                      children: [
                        // Reset & re-check button
                        IconButton(
                          tooltip: 'Cek ulang budget sekarang',
                          icon: Icon(Icons.refresh_rounded,
                              color: const Color(0xFF1960A3), size: 22),
                          onPressed: () async {
                            await _spendingNotifier.resetMonthlyThreshold();
                            final alert = await _spendingNotifier.checkSpendingThreshold(_transactions, budgetStartDate: _budgetStartDate);
                            if (!mounted) return;
                            Navigator.pop(ctx);
                            if (alert != null) {
                              SpendingAlertDialog.show(context, alert,
                                  onGoToPlanner: () => setState(() => _bottomNavIndex = 3));
                            } else {
                              ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
                                content: Text('Spending masih di bawah threshold atau AI Planner belum di-set.'),
                                behavior: SnackBarBehavior.floating,
                              ));
                            }
                          },
                        ),
                        if (alerts.isNotEmpty)
                          TextButton(
                            onPressed: () => _spendingNotifier.clearNotifications(),
                            child: const Text('Hapus', style: TextStyle(color: Color(0xFF1960A3))),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
              if (alerts.isEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 48),
                  child: Column(
                    children: [
                      Container(
                        width: 72, height: 72,
                        decoration: BoxDecoration(
                          color: isDark ? Colors.grey[850] : const Color(0xFFF0F4FA),
                          shape: BoxShape.circle,
                        ),
                        child: Icon(Icons.notifications_off_rounded, size: 36, color: Colors.grey[400]),
                      ),
                      const SizedBox(height: 16),
                      Text('Belum ada notifikasi',
                          style: TextStyle(color: isDark ? Colors.grey[400] : Colors.grey[600],
                              fontSize: 16, fontWeight: FontWeight.w600)),
                      const SizedBox(height: 6),
                      Text('Notifikasi muncul saat budget\nmencapai 25%, 50%, 75%, 90%, 100%+',
                          textAlign: TextAlign.center,
                          style: TextStyle(color: isDark ? Colors.grey[600] : Colors.grey[500], fontSize: 12)),
                    ],
                  ),
                )
              else
                Flexible(
                  child: ListView.builder(
                    shrinkWrap: true,
                    padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
                    itemCount: alerts.length,
                    itemBuilder: (ctx2, i) {
                      final alert = alerts[i];
                      final colorMap = {
                        'info': const Color(0xFF1E88E5),
                        'warning': const Color(0xFFFFA726),
                        'danger': const Color(0xFFEF5350),
                        'critical': const Color(0xFFD32F2F),
                      };
                      final color = colorMap[alert.severity] ?? Colors.blue;
                      final displaySpent  = alert.totalSpent * rate;
                      final displayBudget = alert.spendingBudget * rate;
                      final diff = DateTime.now().difference(alert.createdAt);
                      final timeStr = diff.inMinutes < 1 ? 'Baru saja'
                          : diff.inHours < 1 ? '${diff.inMinutes}m lalu'
                          : diff.inHours < 24 ? '${diff.inHours}j lalu'
                          : DateFormat('d MMM').format(alert.createdAt);

                      return Container(
                        margin: const EdgeInsets.only(bottom: 12),
                        decoration: BoxDecoration(
                          color: isDark ? const Color(0xFF2A2A3A) : const Color(0xFFF8F9FF),
                          borderRadius: BorderRadius.circular(16),
                          border: Border.all(color: color.withOpacity(0.25)),
                        ),
                        child: Column(
                          children: [
                            Padding(
                              padding: const EdgeInsets.all(14),
                              child: Row(
                                children: [
                                  Container(
                                    width: 42, height: 42,
                                    decoration: BoxDecoration(
                                        color: color.withOpacity(0.12),
                                        borderRadius: BorderRadius.circular(12)),
                                    child: Icon(
                                      alert.thresholdPercent >= 100 ? Icons.dangerous_rounded
                                          : alert.thresholdPercent >= 75 ? Icons.error_rounded
                                          : alert.thresholdPercent >= 50 ? Icons.warning_amber_rounded
                                          : Icons.info_rounded,
                                      color: color, size: 20),
                                  ),
                                  const SizedBox(width: 12),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Row(
                                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                          children: [
                                            Expanded(child: Text(alert.title,
                                                style: TextStyle(
                                                    color: isDark ? Colors.white : const Color(0xFF0F172A),
                                                    fontWeight: FontWeight.bold, fontSize: 13))),
                                            Text(timeStr, style: TextStyle(color: Colors.grey[500], fontSize: 10)),
                                          ],
                                        ),
                                        const SizedBox(height: 4),
                                        Text(
                                          '$currency ${NumberFormat('#,###').format(displaySpent.round())} / ${NumberFormat('#,###').format(displayBudget.round())}',
                                          style: TextStyle(color: color, fontSize: 12, fontWeight: FontWeight.w600)),
                                      ],
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                                    decoration: BoxDecoration(
                                        color: color.withOpacity(0.1),
                                        borderRadius: BorderRadius.circular(20)),
                                    child: Text('${alert.thresholdPercent}%',
                                        style: TextStyle(color: color, fontSize: 12, fontWeight: FontWeight.bold)),
                                  ),
                                ],
                              ),
                            ),
                            ClipRRect(
                              borderRadius: const BorderRadius.vertical(bottom: Radius.circular(16)),
                              child: LinearProgressIndicator(
                                value: (alert.thresholdPercent / 100).clamp(0.0, 1.0),
                                backgroundColor: isDark ? Colors.grey[800]! : Colors.grey[200]!,
                                valueColor: AlwaysStoppedAnimation<Color>(color),
                                minHeight: 4,
                              ),
                            ),
                          ],
                        ),
                      );
                    },
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  String _formatAmount(double amount) {
    final currency = currencyNotifier.value;
    final rate = exchangeRates[currency] ?? 1.0;
    double converted = amount * rate;
    
    final formatter = NumberFormat('#,##0.00', 'en_US');
    if (converted == converted.toInt().toDouble()) {
      final intFormatter = NumberFormat('#,##0', 'en_US');
      return '$currency ${intFormatter.format(converted.toInt())}';
    }
    return '$currency ${formatter.format(converted)}';
  }

  String _formatDate(DateTime date) {
    const months = [
      'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
      'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
    ];
    return '${months[date.month - 1]} ${date.day}, ${date.year}';
  }

  List<Transaction> get _filteredTransactions {
    final now = DateTime.now();
    List<Transaction> result;
    switch (_selectedFilterIndex) {
      case 1: // Daily
        result = _transactions.where((t) =>
            t.date.year == now.year &&
            t.date.month == now.month &&
            t.date.day == now.day).toList();
        break;
      case 2: // Weekly
        final weekStart = now.subtract(Duration(days: now.weekday - 1));
        final weekStartDate = DateTime(weekStart.year, weekStart.month, weekStart.day);
        result = _transactions.where((t) => t.date.isAfter(weekStartDate.subtract(const Duration(seconds: 1)))).toList();
        break;
      case 3: // Monthly
        result = _transactions.where((t) =>
            t.date.year == now.year && t.date.month == now.month).toList();
        break;
      case 4: // Yearly
        result = _transactions.where((t) => t.date.year == now.year).toList();
        break;
      default: // All
        result = List.from(_transactions);
    }
    // Apply wallet filter
    if (_selectedWalletFilter != 'All') {
      result = result.where((t) => t.wallet == _selectedWalletFilter).toList();
    }
    return result;
  }

  void _showDeleteConfirmation(Transaction transaction) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: isDark ? const Color(0xFF1E1E1E) : Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: Text('Delete Transaction', style: TextStyle(color: isDark ? Colors.white : Colors.black87)),
        content: Text(
          'Delete "${transaction.description}" — ${_formatAmount(transaction.amount)}?',
          style: TextStyle(color: isDark ? Colors.white70 : Colors.black87),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: Text('Cancel', style: TextStyle(color: Colors.grey[500])),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: Colors.red,
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
            ),
            onPressed: () async {
              Navigator.of(ctx).pop();
              await _dbHelper.deleteTransaction(transaction.id);
              if (!mounted) return;
              setState(() {
                _transactions.removeWhere((t) => t.id == transaction.id);
              });
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(
                  content: const Text('Transaction deleted'),
                  backgroundColor: Colors.grey[700],
                  behavior: SnackBarBehavior.floating,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                ),
              );
            },
            child: const Text('Delete'),
          ),
        ],
      ),
    );
  }

  void _showTransactionOptions(Transaction transaction) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final primaryBlue = const Color(0xFF002045);

    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (ctx) => Container(
        decoration: BoxDecoration(
          color: isDark ? const Color(0xFF1E1E1E) : Colors.white,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
        ),
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Center(
              child: Container(
                width: 40, height: 4,
                decoration: BoxDecoration(color: Colors.grey[400], borderRadius: BorderRadius.circular(2)),
              ),
            ),
            const SizedBox(height: 20),
            Text(
              transaction.description,
              style: TextStyle(
                color: isDark ? Colors.white : primaryBlue,
                fontWeight: FontWeight.bold,
                fontSize: 18,
              ),
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 6),
            Text(
              _formatAmount(transaction.amount),
              style: TextStyle(
                color: transaction.type == TransactionType.cashIn ? const Color(0xFF2E7D32) : const Color(0xFFD32F2F),
                fontWeight: FontWeight.bold,
                fontSize: 22,
              ),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 24),
            // Edit Option
            ListTile(
              leading: Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: const Color(0xFF1960A3).withOpacity(0.12),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: const Icon(Icons.edit_outlined, color: Color(0xFF1960A3)),
              ),
              title: Text(
                'Edit Transaction',
                style: TextStyle(color: isDark ? Colors.white : primaryBlue, fontWeight: FontWeight.bold),
              ),
              trailing: Icon(Icons.chevron_right, color: Colors.grey[400]),
              onTap: () async {
                Navigator.pop(ctx);
                final result = await Navigator.push(
                  context,
                  MaterialPageRoute(builder: (_) => TransactionPage(transactionToEdit: transaction)),
                );
                if (result == true) {
                  _loadTransactions();
                }
              },
            ),
            const Divider(),
            // Delete Option
            ListTile(
              leading: Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: Colors.red.withOpacity(0.12),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: const Icon(Icons.delete_outline, color: Colors.red),
              ),
              title: const Text(
                'Delete Transaction',
                style: TextStyle(color: Colors.red, fontWeight: FontWeight.bold),
              ),
              trailing: Icon(Icons.chevron_right, color: Colors.grey[400]),
              onTap: () {
                Navigator.pop(ctx);
                _showDeleteConfirmation(transaction);
              },
            ),
          ],
        ),
      ),
    );
  }

  // Map category name to icon, background color, and icon color
  Map<String, dynamic> _getCategoryInfo(String category, bool isCashIn) {
    // Expense categories
    const expenseCategories = <String, IconData>{
      'Food': Icons.restaurant,
      'Shop': Icons.shopping_bag_outlined,
      'Transport': Icons.directions_car_outlined,
      'Health': Icons.medical_services_outlined,
      'Game': Icons.sports_esports_outlined,
      'Bills': Icons.receipt_long_outlined,
      'Travel': Icons.flight_outlined,
      'Other': Icons.more_horiz,
    };

    // Income categories
    const incomeCategories = <String, IconData>{
      'Incoming Transfer': Icons.account_balance_wallet_outlined,
      'Other Income': Icons.attach_money,
      'Salary': Icons.work_outline,
    };

    if (isCashIn) {
      final icon = incomeCategories[category] ?? Icons.attach_money;
      return {
        'icon': icon,
        'bgColor': const Color(0xFFFFDDBA),
        'iconColor': const Color(0xFF321B00),
      };
    } else {
      final icon = expenseCategories[category] ?? Icons.more_horiz;
      return {
        'icon': icon,
        'bgColor': const Color(0xFFD3E4FF),
        'iconColor': const Color(0xFF1960A3),
      };
    }
  }

  void _showAllTransactions() {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final sorted = List<Transaction>.from(_filteredTransactions)
      ..sort((a, b) => b.date.compareTo(a.date));
    
    final filteredCashIn = sorted.where((t) => t.type == TransactionType.cashIn).fold(0.0, (s, t) => s + t.amount);
    final filteredCashOut = sorted.where((t) => t.type == TransactionType.cashOut).fold(0.0, (s, t) => s + t.amount);

    Navigator.push(context, MaterialPageRoute(
      builder: (context) => Scaffold(
        backgroundColor: isDark ? const Color(0xFF121212) : const Color(0xFFF8F9FF),
        appBar: AppBar(
          backgroundColor: isDark ? const Color(0xFF121212) : Colors.white,
          elevation: 0,
          scrolledUnderElevation: 0,
          leading: IconButton(
            icon: Icon(Icons.arrow_back, color: isDark ? Colors.white : const Color(0xFF002045)),
            onPressed: () => Navigator.pop(context),
          ),
          title: Text(
            'All Transactions',
            style: TextStyle(color: isDark ? Colors.white : const Color(0xFF002045), fontWeight: FontWeight.bold, fontSize: 18),
          ),
          centerTitle: false,
        ),
        body: sorted.isEmpty
          ? Center(child: Text('No transactions found', style: TextStyle(color: Colors.grey[500], fontSize: 16)))
          : ListView.builder(
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
              itemCount: sorted.length,
              itemBuilder: (context, index) {
                final t = sorted[index];
                final isCashIn = t.type == TransactionType.cashIn;
                double percentage = 0.0;
                if (isCashIn && filteredCashIn > 0) {
                  percentage = t.amount / filteredCashIn;
                } else if (!isCashIn && filteredCashOut > 0) {
                  percentage = t.amount / filteredCashOut;
                }
                if (percentage > 1.0) percentage = 1.0;
                final catInfo = _getCategoryInfo(t.category, isCashIn);

                return GestureDetector(
                  onTap: () => _showTransactionOptions(t),
                  onLongPress: () => _showTransactionOptions(t),
                  child: Container(
                    margin: const EdgeInsets.only(bottom: 12),
                    decoration: BoxDecoration(
                      color: isDark ? const Color(0xFF1E1E1E) : Colors.white,
                      borderRadius: BorderRadius.circular(16),
                      boxShadow: [if (!isDark) BoxShadow(color: Colors.black.withOpacity(0.03), blurRadius: 10, offset: const Offset(0, 2))],
                    ),
                    padding: const EdgeInsets.all(16),
                    child: Row(
                      children: [
                        Container(
                          width: 48, height: 48,
                          decoration: BoxDecoration(color: catInfo['bgColor'] as Color, borderRadius: BorderRadius.circular(12)),
                          child: Icon(catInfo['icon'] as IconData, color: catInfo['iconColor'] as Color),
                        ),
                        const SizedBox(width: 16),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(t.description, style: TextStyle(color: isDark ? Colors.white : const Color(0xFF0D1C2E), fontWeight: FontWeight.bold, fontSize: 14), overflow: TextOverflow.ellipsis),
                              const SizedBox(height: 4),
                              Text(_formatDate(t.date), style: TextStyle(color: isDark ? Colors.grey[500] : Colors.grey[400], fontSize: 12)),
                            ],
                          ),
                        ),
                        const SizedBox(width: 16),
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: [
                            Text(
                              '${isCashIn ? '+' : '-'}${_formatAmount(t.amount)}',
                              style: TextStyle(
                                color: isCashIn ? const Color(0xFF2E7D32) : const Color(0xFFD32F2F),
                                fontWeight: FontWeight.bold,
                                fontSize: 16,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text('${(percentage * 100).toInt()}% of ${isCashIn ? 'Income' : 'Expenses'}', style: TextStyle(color: isDark ? Colors.grey[400] : const Color(0xFF43474E), fontSize: 12)),
                          ],
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
      ),
    ));
  }

  Widget _buildOverviewTab() {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final filtered = _filteredTransactions;
    final currency = currencyNotifier.value;
    
    // Filter transaksi hanya dari wallet yang terdaftar saat "All" dipilih
    // Ini mencegah transaksi lama (wallet "Personal"/orphan) merusak total balance
    final knownWalletNames = walletsNotifier.value.map((w) => w.name).toSet();
    final effectiveTransactions = _selectedWalletFilter == 'All'
        ? _filteredTransactions.where((t) => knownWalletNames.contains(t.wallet)).toList()
        : _filteredTransactions;

    final filteredCashIn  = effectiveTransactions.where((t) => t.type == TransactionType.cashIn).fold(0.0, (s, t) => s + t.amount);
    final filteredCashOut = effectiveTransactions.where((t) => t.type == TransactionType.cashOut).fold(0.0, (s, t) => s + t.amount);
    final filteredBalance = filteredCashIn - filteredCashOut;

    return SingleChildScrollView(
      physics: const AlwaysScrollableScrollPhysics(parent: BouncingScrollPhysics()),
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // BALANCE CARD
          Container(
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                colors: [Color(0xFF1A365D), Color(0xFF00477F)],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ),
              borderRadius: BorderRadius.circular(24),
              boxShadow: [
                if (!isDark) BoxShadow(color: const Color(0xFF00477F).withOpacity(0.2), blurRadius: 20, offset: const Offset(0, 10)),
              ],
            ),
            padding: const EdgeInsets.all(24),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Label row
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      'TOTAL NET WORTH',
                      style: TextStyle(color: Colors.blue.shade200, fontSize: 12, fontWeight: FontWeight.w600, letterSpacing: 1.5),
                    ),
                    GestureDetector(
                      onTap: () => setState(() => _isBalanceHidden = !_isBalanceHidden),
                      child: AnimatedSwitcher(
                        duration: const Duration(milliseconds: 250),
                        child: Icon(
                          _isBalanceHidden ? Icons.visibility_off_rounded : Icons.visibility_rounded,
                          key: ValueKey(_isBalanceHidden),
                          color: Colors.blue.shade200,
                          size: 20,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                AnimatedSwitcher(
                  duration: const Duration(milliseconds: 300),
                  transitionBuilder: (child, anim) => FadeTransition(
                    opacity: anim,
                    child: SlideTransition(
                      position: Tween<Offset>(begin: const Offset(0, 0.2), end: Offset.zero).animate(anim),
                      child: child,
                    ),
                  ),
                  child: _isBalanceHidden
                      ? Text(
                          '••••••',
                          key: const ValueKey('hidden'),
                          style: const TextStyle(color: Colors.white, fontSize: 36, fontWeight: FontWeight.bold, letterSpacing: 4),
                        )
                      : Text(
                          _formatAmount(filteredBalance),
                          key: const ValueKey('visible'),
                          style: const TextStyle(color: Colors.white, fontSize: 36, fontWeight: FontWeight.bold, letterSpacing: -1),
                        ),
                ),
                // Sub-info: income/expense mini row
                if (!_isBalanceHidden) ...
                  [
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Icon(Icons.arrow_upward, color: Colors.greenAccent.shade200, size: 14),
                        const SizedBox(width: 4),
                        Text(_formatAmount(filteredCashIn),
                            style: TextStyle(color: Colors.greenAccent.shade200, fontSize: 13, fontWeight: FontWeight.w600)),
                        const SizedBox(width: 16),
                        Icon(Icons.arrow_downward, color: Colors.red.shade200, size: 14),
                        const SizedBox(width: 4),
                        Text(_formatAmount(filteredCashOut),
                            style: TextStyle(color: Colors.red.shade200, fontSize: 13, fontWeight: FontWeight.w600)),
                      ],
                    ),
                  ],
                const SizedBox(height: 20),
                SizedBox(
                  width: double.infinity,
                  child: ElevatedButton.icon(
                    onPressed: () async {
                      final result = await Navigator.push(context, MaterialPageRoute(builder: (context) => const TransactionPage()));
                      if (result == true) _loadTransactions();
                    },
                    icon: const Icon(Icons.add, color: Color(0xFF1960A3)),
                    label: const Text('Add Transaction', style: TextStyle(color: Color(0xFF1960A3), fontWeight: FontWeight.bold, fontSize: 16)),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(vertical: 14),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(30)),
                      elevation: 0,
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),

          // WALLET FILTER CHIPS
          ValueListenableBuilder<List<Wallet>>(
            valueListenable: walletsNotifier,
            builder: (context, wallets, _) {
              final options = ['All', ...wallets.map((w) => w.name)];
              return SizedBox(
                height: 38,
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  itemCount: options.length,
                  separatorBuilder: (_, __) => const SizedBox(width: 8),
                  itemBuilder: (context, i) {
                    final label = options[i];
                    final isSelected = _selectedWalletFilter == label;
                    Wallet? wObj;
                    if (i > 0) {
                      wObj = wallets.firstWhere((w) => w.name == label, orElse: () => wallets.first);
                    }
                    return GestureDetector(
                      onTap: () => setState(() => _selectedWalletFilter = label),
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 200),
                        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                        decoration: BoxDecoration(
                          color: isSelected
                              ? (wObj != null ? wObj.color : const Color(0xFF1960A3))
                              : (isDark ? const Color(0xFF1E1E1E) : Colors.white),
                          borderRadius: BorderRadius.circular(20),
                          border: Border.all(
                            color: isSelected
                                ? Colors.transparent
                                : (isDark ? Colors.grey[800]! : const Color(0xFFE0E0E0)),
                          ),
                          boxShadow: isSelected
                              ? [BoxShadow(
                                  color: (wObj != null ? wObj.color : const Color(0xFF1960A3)).withOpacity(0.3),
                                  blurRadius: 8, offset: const Offset(0, 3))]
                              : null,
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (wObj != null) ...
                              [
                                Icon(wObj.icon,
                                    color: isSelected ? Colors.white : wObj.color,
                                    size: 14),
                                const SizedBox(width: 6),
                              ],
                            if (i == 0 && isSelected)
                              const Padding(
                                padding: EdgeInsets.only(right: 6),
                                child: Icon(Icons.wallet, color: Colors.white, size: 14),
                              ),
                            Text(
                              label,
                              style: TextStyle(
                                color: isSelected
                                    ? Colors.white
                                    : (isDark ? Colors.grey[300] : const Color(0xFF43474E)),
                                fontWeight: isSelected ? FontWeight.bold : FontWeight.w500,
                                fontSize: 13,
                              ),
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
              );
            },
          ),
          const SizedBox(height: 16),
          
          // STATS BENTO GRID
          Row(
            children: [
              Expanded(
                child: Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: isDark ? const Color(0xFF1E1E1E) : Colors.white,
                    borderRadius: BorderRadius.circular(16),
                    boxShadow: [if (!isDark) BoxShadow(color: Colors.black.withOpacity(0.05), blurRadius: 20, offset: const Offset(0, 4))],
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Icon(Icons.trending_up, color: Color(0xFF1960A3)),
                      const SizedBox(height: 8),
                      Text(
                        _selectedWalletFilter == 'All' ? 'Income' : '${_selectedWalletFilter} In',
                        style: TextStyle(color: isDark ? Colors.grey[400] : const Color(0xFF43474E), fontSize: 12, fontWeight: FontWeight.w600),
                        overflow: TextOverflow.ellipsis,
                      ),
                      const SizedBox(height: 4),
                      Text(
                        _isBalanceHidden ? '••••' : '+${_formatAmount(filteredCashIn)}',
                        style: const TextStyle(color: Color(0xFF1960A3), fontSize: 18, fontWeight: FontWeight.bold),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: isDark ? const Color(0xFF1E1E1E) : Colors.white,
                    borderRadius: BorderRadius.circular(16),
                    boxShadow: [if (!isDark) BoxShadow(color: Colors.black.withOpacity(0.05), blurRadius: 20, offset: const Offset(0, 4))],
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Icon(Icons.trending_down, color: Color(0xFFBA1A1A)),
                      const SizedBox(height: 8),
                      Text(
                        _selectedWalletFilter == 'All' ? 'Expenses' : '${_selectedWalletFilter} Out',
                        style: TextStyle(color: isDark ? Colors.grey[400] : const Color(0xFF43474E), fontSize: 12, fontWeight: FontWeight.w600),
                        overflow: TextOverflow.ellipsis,
                      ),
                      const SizedBox(height: 4),
                      Text(
                        _isBalanceHidden ? '••••' : '-${_formatAmount(filteredCashOut)}',
                        style: const TextStyle(color: Color(0xFFBA1A1A), fontSize: 18, fontWeight: FontWeight.bold),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 20),

          // CHART SECTION
          Container(
            decoration: BoxDecoration(
              color: isDark ? const Color(0xFF1E1E1E) : Colors.white,
              borderRadius: BorderRadius.circular(24),
              boxShadow: [if (!isDark) BoxShadow(color: Colors.black.withOpacity(0.05), blurRadius: 20, offset: const Offset(0, 4))],
            ),
            padding: const EdgeInsets.all(20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('Spending Insights', style: TextStyle(color: isDark ? Colors.white : const Color(0xFF0D1C2E), fontSize: 18, fontWeight: FontWeight.w600)),
                        const SizedBox(height: 4),
                        Text('Performance overview', style: TextStyle(color: isDark ? Colors.grey[400] : const Color(0xFF43474E), fontSize: 14)),
                      ],
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                      decoration: BoxDecoration(
                        color: isDark ? const Color(0xFF1960A3).withOpacity(0.2) : const Color(0xFFEFF4FF),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: DropdownButtonHideUnderline(
                        child: DropdownButton<int>(
                          value: _selectedFilterIndex,
                          isDense: true,
                          icon: const Icon(Icons.expand_more, size: 16, color: Color(0xFF1960A3)),
                          style: const TextStyle(color: Color(0xFF1960A3), fontSize: 12, fontWeight: FontWeight.bold),
                          dropdownColor: isDark ? const Color(0xFF1E1E1E) : Colors.white,
                          items: _filters.asMap().entries.map((entry) => DropdownMenuItem(value: entry.key, child: Text(entry.value))).toList(),
                          onChanged: (val) { if (val != null) setState(() => _selectedFilterIndex = val); },
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 20),
                Container(
                  height: 220,
                  decoration: BoxDecoration(color: Colors.transparent, borderRadius: BorderRadius.circular(16)),
                  child: ReportChartCard(transactions: filtered),
                ),
              ],
            ),
          ),
          const SizedBox(height: 24),

          // TOP CATEGORIES
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text('Recent Transactions', style: TextStyle(color: isDark ? Colors.white : const Color(0xFF0D1C2E), fontSize: 18, fontWeight: FontWeight.w600)),
              TextButton(onPressed: () => _showAllTransactions(), child: const Text('See All', style: TextStyle(color: Color(0xFF1960A3), fontWeight: FontWeight.bold))),
            ],
          ),
          const SizedBox(height: 8),
          if (filtered.isEmpty)
            Center(child: Padding(padding: const EdgeInsets.all(32.0), child: Text('No transactions found', style: TextStyle(color: isDark ? Colors.grey[500] : Colors.grey[400]))))
          else
            ...(List<Transaction>.from(filtered)..sort((a, b) => b.date.compareTo(a.date))).take(5).map((t) {
              final isCashIn = t.type == TransactionType.cashIn;
              double percentage = 0.0;
              if (isCashIn && filteredCashIn > 0) {
                percentage = t.amount / filteredCashIn;
              } else if (!isCashIn && filteredCashOut > 0) {
                percentage = t.amount / filteredCashOut;
              }
              if (percentage > 1.0) percentage = 1.0;
              final catInfo = _getCategoryInfo(t.category, isCashIn);
              
              return GestureDetector(
                onTap: () => _showTransactionOptions(t),
                onLongPress: () => _showTransactionOptions(t),
                child: Container(
                  margin: const EdgeInsets.only(bottom: 12),
                  decoration: BoxDecoration(
                    color: isDark ? const Color(0xFF1E1E1E) : Colors.white,
                    borderRadius: BorderRadius.circular(16),
                    boxShadow: [if (!isDark) BoxShadow(color: Colors.black.withOpacity(0.03), blurRadius: 10, offset: const Offset(0, 2))],
                  ),
                  padding: const EdgeInsets.all(16),
                  child: Row(
                    children: [
                      Container(
                        width: 48, height: 48,
                        decoration: BoxDecoration(color: catInfo['bgColor'] as Color, borderRadius: BorderRadius.circular(12)),
                        child: Icon(catInfo['icon'] as IconData, color: catInfo['iconColor'] as Color),
                      ),
                      const SizedBox(width: 16),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(t.description, style: TextStyle(color: isDark ? Colors.white : const Color(0xFF0D1C2E), fontWeight: FontWeight.bold, fontSize: 14), overflow: TextOverflow.ellipsis),
                            const SizedBox(height: 8),
                            Stack(
                              children: [
                                Container(height: 6, decoration: BoxDecoration(color: isDark ? Colors.grey[800] : const Color(0xFFEFF4FF), borderRadius: BorderRadius.circular(3))),
                                Container(height: 6, width: MediaQuery.of(context).size.width * 0.4 * percentage, decoration: BoxDecoration(color: isCashIn ? const Color(0xFF2E7D32) : const Color(0xFF1960A3), borderRadius: BorderRadius.circular(3))),
                              ],
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 16),
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          Text(
                            '${isCashIn ? '+' : '-'}${_formatAmount(t.amount)}',
                            style: TextStyle(
                              color: isCashIn ? const Color(0xFF2E7D32) : const Color(0xFFD32F2F),
                              fontWeight: FontWeight.bold,
                              fontSize: 16,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text('${(percentage * 100).toInt()}% of ${isCashIn ? 'Income' : 'Expenses'}', style: TextStyle(color: isDark ? Colors.grey[400] : const Color(0xFF43474E), fontSize: 12)),
                        ],
                      ),
                    ],
                  ),
                ),
              );
            }),
            
          const SizedBox(height: 80),
        ],
      ),
    );
  }

  Widget _buildWalletTab() {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return ValueListenableBuilder<List<Wallet>>(
      valueListenable: walletsNotifier,
      builder: (context, wallets, _) {
        // Hanya hitung transaksi dari wallet yang terdaftar
        // Transaksi orphan (wallet lama) tidak ikut dihitung
        final knownWalletNames = wallets.map((w) => w.name).toSet();
        final Map<String, double> walletBalances = {for (var w in wallets) w.name: 0.0};
        for (var t in _transactions) {
          if (!knownWalletNames.contains(t.wallet)) continue; // skip orphan
          final delta = t.type == TransactionType.cashIn ? t.amount : -t.amount;
          walletBalances[t.wallet] = (walletBalances[t.wallet] ?? 0) + delta;
        }
        // Total hanya dari wallet yang terdaftar (konsisten dengan overview "All")
        final totalBalance = wallets.fold(0.0, (s, w) => s + (walletBalances[w.name] ?? 0));

        return SingleChildScrollView(
          physics: const AlwaysScrollableScrollPhysics(parent: BouncingScrollPhysics()),
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 100),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // ── HEADER ──────────────────────────────────
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text('My Wallets',
                      style: TextStyle(
                          color: isDark ? Colors.white : const Color(0xFF0D1C2E),
                          fontSize: 24,
                          fontWeight: FontWeight.bold)),
                  ValueListenableBuilder<String>(
                    valueListenable: currencyNotifier,
                    builder: (context, currency, _) => Container(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                      decoration: BoxDecoration(
                          color: isDark ? const Color(0xFF1960A3).withOpacity(0.2) : const Color(0xFFEFF4FF),
                          borderRadius: BorderRadius.circular(8)),
                      child: DropdownButtonHideUnderline(
                        child: DropdownButton<String>(
                          value: currency,
                          isDense: true,
                          icon: const Icon(Icons.expand_more, size: 16, color: Color(0xFF1960A3)),
                          style: const TextStyle(color: Color(0xFF1960A3), fontSize: 16, fontWeight: FontWeight.bold),
                          dropdownColor: isDark ? const Color(0xFF1E1E1E) : Colors.white,
                          items: ['₱', '\$', '€', '£', '¥', 'Rp']
                              .map((c) => DropdownMenuItem(value: c, child: Text(c)))
                              .toList(),
                          onChanged: (val) { if (val != null) currencyNotifier.value = val; },
                        ),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 20),

              // ── TOTAL BALANCE CARD ───────────────────────
              Container(
                padding: const EdgeInsets.all(24),
                decoration: BoxDecoration(
                  gradient: const LinearGradient(
                      colors: [Color(0xFF1A365D), Color(0xFF00477F)],
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight),
                  borderRadius: BorderRadius.circular(24),
                  boxShadow: [
                    if (!isDark)
                      BoxShadow(color: const Color(0xFF00477F).withOpacity(0.25), blurRadius: 20, offset: const Offset(0, 10))
                  ],
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('TOTAL SALDO',
                        style: TextStyle(color: Colors.blue.shade200, fontSize: 12, fontWeight: FontWeight.w600, letterSpacing: 1.5)),
                    const SizedBox(height: 8),
                    Text(_formatAmount(totalBalance),
                        style: const TextStyle(color: Colors.white, fontSize: 32, fontWeight: FontWeight.bold, letterSpacing: -0.5)),
                    const SizedBox(height: 4),
                    Text('${wallets.length} wallet aktif',
                        style: TextStyle(color: Colors.blue.shade200, fontSize: 13)),
                  ],
                ),
              ),
              const SizedBox(height: 24),

              Text('Semua Wallet',
                  style: TextStyle(
                      color: isDark ? Colors.white : const Color(0xFF0D1C2E),
                      fontSize: 18,
                      fontWeight: FontWeight.w600)),
              const SizedBox(height: 12),

              // ── DAFTAR WALLET ─────────────────────────────
              if (wallets.isEmpty)
                Center(
                  child: Padding(
                    padding: const EdgeInsets.all(40),
                    child: Column(
                      children: [
                        Icon(Icons.account_balance_wallet_outlined, size: 56, color: Colors.grey[400]),
                        const SizedBox(height: 12),
                        Text('Belum ada wallet',
                            style: TextStyle(color: isDark ? Colors.grey[500] : Colors.grey[400], fontSize: 16)),
                        const SizedBox(height: 6),
                        Text('Tap "+" untuk tambah wallet baru',
                            style: TextStyle(color: isDark ? Colors.grey[600] : Colors.grey[500], fontSize: 13)),
                      ],
                    ),
                  ),
                )
              else
                ...wallets.map((wallet) {
                  final balance = walletBalances[wallet.name] ?? 0;
                  final txCount = _transactions.where((t) => t.wallet == wallet.name).length;
                  return GestureDetector(
                    onTap: () async {
                      final result = await Navigator.push(
                          context, MaterialPageRoute(builder: (_) => AddWalletPage(wallet: wallet)));
                      if (result == true) setState(() {});
                    },
                    child: Container(
                      margin: const EdgeInsets.only(bottom: 14),
                      decoration: BoxDecoration(
                        color: isDark ? const Color(0xFF1E1E1E) : Colors.white,
                        borderRadius: BorderRadius.circular(20),
                        boxShadow: [
                          if (!isDark)
                            BoxShadow(color: Colors.black.withOpacity(0.05), blurRadius: 16, offset: const Offset(0, 4))
                        ],
                      ),
                      padding: const EdgeInsets.all(20),
                      child: Row(
                        children: [
                          Container(
                            width: 56, height: 56,
                            decoration: BoxDecoration(
                                color: wallet.color, borderRadius: BorderRadius.circular(16)),
                            child: Icon(wallet.icon, color: Colors.white, size: 28),
                          ),
                          const SizedBox(width: 16),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(wallet.name,
                                    style: TextStyle(
                                        color: isDark ? Colors.white : const Color(0xFF0D1C2E),
                                        fontSize: 16,
                                        fontWeight: FontWeight.bold)),
                                const SizedBox(height: 4),
                                Text('$txCount transaksi',
                                    style: TextStyle(
                                        color: isDark ? Colors.grey[500] : const Color(0xFF43474E),
                                        fontSize: 12)),
                              ],
                            ),
                          ),
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.end,
                            children: [
                              Text(
                                _formatAmount(balance),
                                style: TextStyle(
                                    color: balance >= 0
                                        ? (isDark ? Colors.white : const Color(0xFF0D1C2E))
                                        : Colors.red,
                                    fontSize: 18,
                                    fontWeight: FontWeight.bold),
                              ),
                              const SizedBox(height: 4),
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                                decoration: BoxDecoration(
                                    color: wallet.color.withOpacity(0.12),
                                    borderRadius: BorderRadius.circular(20)),
                                child: Text('Edit',
                                    style: TextStyle(
                                        color: wallet.color, fontSize: 11, fontWeight: FontWeight.w600)),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  );
                }),
            ],
          ),
        );
      },
    );
  }

  Widget _buildBudgetTab() {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final currency = currencyNotifier.value;
    final rate = exchangeRates[currency] ?? 1.0;

    // Calculate days left in the current month
    final now = DateTime.now();
    final lastDay = DateTime(now.year, now.month + 1, 0).day;
    final daysLeft = lastDay - now.day;

    // Calculate total budget and total spent per category for this month
    double totalBudgetAmount = 0;
    double totalSpent = 0;

    // Only count spending AFTER the budget start date
    final budgetStart = _budgetStartDate;
    final monthTransactions = _transactions.where((t) =>
        t.type == TransactionType.cashOut &&
        t.date.year == now.year &&
        t.date.month == now.month &&
        (budgetStart == null || t.date.isAfter(budgetStart) || t.date.isAtSameMomentAs(budgetStart))).toList();

    // Category spending map
    final Map<String, double> categorySpending = {};
    for (var t in monthTransactions) {
      categorySpending[t.category] = (categorySpending[t.category] ?? 0) + t.amount;
      totalSpent += t.amount;
    }
    // Calculate totals from budgets
    for (var b in _budgets) {
      totalBudgetAmount += b['amount'] as double;
    }

    // Calculate total balance (net worth)
    final knownWalletNames = walletsNotifier.value.map((w) => w.name).toSet();
    double totalBalance = 0.0;
    for (var t in _transactions) {
      if (!knownWalletNames.contains(t.wallet)) continue;
      final delta = t.type == TransactionType.cashIn ? t.amount : -t.amount;
      totalBalance += delta;
    }

    final amountCanSpend = (totalBudgetAmount - totalSpent).clamp(0.0, double.infinity);
    final spendingRatio = totalBudgetAmount > 0 ? (totalSpent / totalBudgetAmount).clamp(0.0, 1.5) : 0.0;

    return SingleChildScrollView(
      physics: const AlwaysScrollableScrollPhysics(parent: BouncingScrollPhysics()),
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Header
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text('Budget', style: TextStyle(color: isDark ? Colors.white : const Color(0xFF0D1C2E), fontSize: 24, fontWeight: FontWeight.bold)),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                decoration: BoxDecoration(
                  color: isDark ? const Color(0xFF1960A3).withOpacity(0.2) : const Color(0xFFEFF4FF),
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Text(
                  DateFormat('MMMM yyyy').format(now),
                  style: const TextStyle(color: Color(0xFF1960A3), fontSize: 12, fontWeight: FontWeight.bold),
                ),
              ),
            ],
          ),
          const SizedBox(height: 24),

          // Gauge Card
          Container(
            decoration: BoxDecoration(
              color: isDark ? const Color(0xFF1E1E1E) : Colors.white,
              borderRadius: BorderRadius.circular(24),
              boxShadow: [if (!isDark) BoxShadow(color: Colors.black.withOpacity(0.05), blurRadius: 20, offset: const Offset(0, 4))],
            ),
            padding: const EdgeInsets.all(24),
            child: Column(
              children: [
                // Total Balance Display
                Column(
                  children: [
                    Text(
                      'Total Balance',
                      style: TextStyle(
                        color: isDark ? Colors.grey[400] : Colors.grey[600],
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        letterSpacing: 0.5,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      _formatAmount(totalBalance),
                      style: TextStyle(
                        color: isDark ? Colors.white : const Color(0xFF0D1C2E),
                        fontSize: 20,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 16),
                    Divider(color: isDark ? Colors.grey[800] : Colors.grey[200], height: 1),
                    const SizedBox(height: 16),
                  ],
                ),
                // Gauge
                SizedBox(
                  height: 180,
                  child: CustomPaint(
                    size: const Size(240, 180),
                    painter: _BudgetGaugePainter(
                      ratio: spendingRatio.toDouble(),
                      isDark: isDark,
                    ),
                    child: Center(
                      child: Padding(
                        padding: const EdgeInsets.only(top: 40),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              'Amount you can spend',
                              style: TextStyle(color: isDark ? Colors.grey[400] : Colors.grey[600], fontSize: 12),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              '$currency ${NumberFormat('#,###').format((amountCanSpend * rate).round())}',
                              style: TextStyle(
                                color: amountCanSpend > 0
                                    ? const Color(0xFF2E7D32)
                                    : const Color(0xFFD32F2F),
                                fontSize: 28,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 16),

                // Stats row
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                  children: [
                    _buildStatItem(
                      '$currency ${_formatCompact(totalBudgetAmount * rate)}',
                      'Total budgets',
                      isDark,
                    ),
                    Container(width: 1, height: 36, color: isDark ? Colors.grey[700] : Colors.grey[300]),
                    _buildStatItem(
                      '$currency ${_formatCompact(totalSpent * rate)}',
                      'Total spent',
                      isDark,
                    ),
                    Container(width: 1, height: 36, color: isDark ? Colors.grey[700] : Colors.grey[300]),
                    _buildStatItem(
                      '$daysLeft days',
                      'End of month',
                      isDark,
                    ),
                  ],
                ),
                const SizedBox(height: 20),

                // Create Budget button
                SizedBox(
                  width: double.infinity,
                  child: ElevatedButton(
                    onPressed: _showCreateBudgetDialog,
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF2E7D32),
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(vertical: 14),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(30)),
                      elevation: 0,
                    ),
                    child: const Text('Create Budget', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
                  ),
                ),
                const SizedBox(height: 12),

                // Sync from AI Planner button
                SizedBox(
                  width: double.infinity,
                  child: ElevatedButton.icon(
                    onPressed: _syncFromAiPlanner,
                    icon: const Icon(Icons.auto_awesome, size: 20),
                    label: const Text('Sync from AI Planner', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF1960A3),
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(vertical: 14),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(30)),
                      elevation: 0,
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 24),

          // Budget list
          if (_budgets.isEmpty)
            Container(
              padding: const EdgeInsets.all(32),
              decoration: BoxDecoration(
                color: isDark ? const Color(0xFF1E1E1E) : Colors.white,
                borderRadius: BorderRadius.circular(24),
              ),
              child: Column(
                children: [
                  Icon(Icons.account_balance_wallet_outlined, size: 48, color: Colors.grey[400]),
                  const SizedBox(height: 12),
                  Text('No budgets yet', style: TextStyle(color: isDark ? Colors.grey[400] : Colors.grey[600], fontSize: 16, fontWeight: FontWeight.w600)),
                  const SizedBox(height: 4),
                  Text('Tap "Create Budget" to get started', style: TextStyle(color: Colors.grey[500], fontSize: 13)),
                ],
              ),
            )
          else
            ..._budgets.map((budget) {
              final category = budget['category'] as String;
              final limit = budget['amount'] as double;
              final spent = categorySpending[category] ?? 0.0;
              final left = limit - spent;
              final progress = limit > 0 ? (spent / limit).clamp(0.0, 1.0) : 0.0;
              final isOverspent = spent > limit;
              final catInfo = _getCategoryInfo(category, false);

              return GestureDetector(
                onTap: () => _showBudgetOptions(
                  category: category,
                  limitBase: limit,
                  spentBase: spent,
                  leftBase: left,
                  rate: rate,
                  currency: currency,
                ),
                onLongPress: () => _showBudgetOptions(
                  category: category,
                  limitBase: limit,
                  spentBase: spent,
                  leftBase: left,
                  rate: rate,
                  currency: currency,
                ),
                child: Container(
                  margin: const EdgeInsets.only(bottom: 12),
                  decoration: BoxDecoration(
                    color: isDark ? const Color(0xFF1E1E1E) : Colors.white,
                    borderRadius: BorderRadius.circular(16),
                    boxShadow: [if (!isDark) BoxShadow(color: Colors.black.withOpacity(0.03), blurRadius: 10, offset: const Offset(0, 2))],
                  ),
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    children: [
                      Row(
                        children: [
                          Container(
                            width: 44, height: 44,
                            decoration: BoxDecoration(
                              color: catInfo['bgColor'] as Color,
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: Icon(catInfo['icon'] as IconData, color: catInfo['iconColor'] as Color, size: 22),
                          ),
                          const SizedBox(width: 14),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(category, style: TextStyle(color: isDark ? Colors.white : const Color(0xFF0D1C2E), fontWeight: FontWeight.bold, fontSize: 15)),
                                const SizedBox(height: 4),
                                Text(
                                  isOverspent
                                      ? 'Overspent $currency ${NumberFormat('#,###').format(((spent - limit) * rate).round())}'
                                      : 'Left $currency ${NumberFormat('#,###').format((left * rate).round())}',
                                  style: TextStyle(
                                    color: isOverspent ? const Color(0xFFD32F2F) : const Color(0xFF2E7D32),
                                    fontSize: 12,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          Text(
                            '$currency ${NumberFormat('#,###').format((limit * rate).round())}',
                            style: TextStyle(color: isDark ? Colors.white : const Color(0xFF0D1C2E), fontWeight: FontWeight.bold, fontSize: 16),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      // Progress bar
                      ClipRRect(
                        borderRadius: BorderRadius.circular(4),
                        child: LinearProgressIndicator(
                          value: progress.toDouble(),
                          backgroundColor: isDark ? Colors.grey[800] : const Color(0xFFEFF4FF),
                          valueColor: AlwaysStoppedAnimation<Color>(
                            isOverspent ? const Color(0xFFD32F2F) : const Color(0xFF2E7D32),
                          ),
                          minHeight: 8,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text(
                            'Spent: $currency ${NumberFormat('#,###').format((spent * rate).round())}',
                            style: TextStyle(color: isDark ? Colors.grey[500] : Colors.grey[600], fontSize: 11),
                          ),
                          Text(
                            DateFormat('MMMM').format(now),
                            style: TextStyle(color: isDark ? Colors.grey[500] : Colors.grey[600], fontSize: 11),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              );
            }),
          const SizedBox(height: 80),
        ],
      ),
    );
  }

  Widget _buildStatItem(String value, String label, bool isDark) {
    return Column(
      children: [
        Text(value, style: TextStyle(color: isDark ? Colors.white : const Color(0xFF0D1C2E), fontSize: 14, fontWeight: FontWeight.bold)),
        const SizedBox(height: 4),
        Text(label, style: TextStyle(color: isDark ? Colors.grey[500] : Colors.grey[600], fontSize: 11)),
      ],
    );
  }

  String _formatCompact(double value) {
    if (value >= 1000000000) return '${(value / 1000000000).toStringAsFixed(1)} B';
    if (value >= 1000000) return '${(value / 1000000).toStringAsFixed(1)} M';
    if (value >= 1000) return '${(value / 1000).toStringAsFixed(1)} K';
    return NumberFormat('#,###').format(value.round());
  }

  void _showCreateBudgetDialog() {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final amountController = TextEditingController();
    String selectedCategory = 'Food';

    final allCategories = ['Food', 'Shop', 'Transport', 'Health', 'Game', 'Bills', 'Travel', 'Other'];
    // Filter out categories that already have a budget
    final existingCategories = _budgets.map((b) => b['category'] as String).toSet();
    final availableCategories = allCategories.where((c) => !existingCategories.contains(c)).toList();

    if (availableCategories.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('All categories already have budgets')),
      );
      return;
    }
    selectedCategory = availableCategories.first;

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          backgroundColor: isDark ? const Color(0xFF1E1E1E) : Colors.white,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
          title: Text('Create Budget', style: TextStyle(color: isDark ? Colors.white : const Color(0xFF0D1C2E), fontWeight: FontWeight.bold)),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('Category', style: TextStyle(color: isDark ? Colors.grey[400] : Colors.grey[600], fontSize: 13, fontWeight: FontWeight.w600)),
              const SizedBox(height: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                decoration: BoxDecoration(
                  color: isDark ? Colors.grey[850] : const Color(0xFFF0F4FA),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: DropdownButtonHideUnderline(
                  child: DropdownButton<String>(
                    value: selectedCategory,
                    isExpanded: true,
                    dropdownColor: isDark ? const Color(0xFF2A2A2A) : Colors.white,
                    style: TextStyle(color: isDark ? Colors.white : const Color(0xFF0D1C2E), fontSize: 15),
                    items: availableCategories.map((c) {
                      final catInfo = _getCategoryInfo(c, false);
                      return DropdownMenuItem(
                        value: c,
                        child: Row(
                          children: [
                            Icon(catInfo['icon'] as IconData, color: catInfo['iconColor'] as Color, size: 20),
                            const SizedBox(width: 12),
                            Text(c),
                          ],
                        ),
                      );
                    }).toList(),
                    onChanged: (val) {
                      if (val != null) setDialogState(() => selectedCategory = val);
                    },
                  ),
                ),
              ),
              const SizedBox(height: 16),
              Text('Budget Amount', style: TextStyle(color: isDark ? Colors.grey[400] : Colors.grey[600], fontSize: 13, fontWeight: FontWeight.w600)),
              const SizedBox(height: 8),
              Container(
                decoration: BoxDecoration(
                  color: isDark ? Colors.grey[850] : const Color(0xFFF0F4FA),
                  borderRadius: BorderRadius.circular(12),
                ),
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: TextField(
                  controller: amountController,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  style: TextStyle(color: isDark ? Colors.white : const Color(0xFF0D1C2E), fontSize: 18, fontWeight: FontWeight.bold),
                  decoration: InputDecoration(
                    border: InputBorder.none,
                    prefixText: '${currencyNotifier.value} ',
                    prefixStyle: TextStyle(color: isDark ? Colors.white : const Color(0xFF0D1C2E), fontSize: 18, fontWeight: FontWeight.bold),
                    hintText: '0',
                    hintStyle: TextStyle(color: Colors.grey[500]),
                  ),
                  onChanged: (val) {
                    String raw = val.replaceAll(RegExp(r'[^0-9]'), '');
                    if (raw.isNotEmpty) {
                      try {
                        String formatted = NumberFormat('#,###').format(int.parse(raw));
                        if (val != formatted) {
                          amountController.value = TextEditingValue(
                            text: formatted,
                            selection: TextSelection.collapsed(offset: formatted.length),
                          );
                        }
                      } catch (e) {}
                    }
                  },
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: Text('Cancel', style: TextStyle(color: Colors.grey[500])),
            ),
            ElevatedButton(
              onPressed: () {
                final amountText = amountController.text.replaceAll(RegExp(r'[^0-9]'), '');
                final amount = double.tryParse(amountText);
                if (amount == null || amount <= 0) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(content: Text('Please enter a valid amount')),
                  );
                  return;
                }
                final r = exchangeRates[currencyNotifier.value] ?? 1.0;
                final baseAmount = amount / r;
                _addBudget(selectedCategory, baseAmount);
                Navigator.pop(ctx);
              },
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF2E7D32),
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
              ),
              child: const Text('Create', style: TextStyle(fontWeight: FontWeight.bold)),
            ),
          ],
        ),
      ),
    );
  }

  void _showDeleteBudgetDialog(String category) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: isDark ? const Color(0xFF1E1E1E) : Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: Text('Delete Budget', style: TextStyle(color: isDark ? Colors.white : Colors.black87)),
        content: Text('Delete budget for "$category"?', style: TextStyle(color: isDark ? Colors.white70 : Colors.black87)),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text('Cancel', style: TextStyle(color: Colors.grey[500])),
          ),
          ElevatedButton(
            onPressed: () {
              _removeBudget(category);
              Navigator.pop(ctx);
            },
            style: ElevatedButton.styleFrom(
              backgroundColor: Colors.red,
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
            ),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
  }

  void _showEditBudgetDialog(String category, double currentLimitBase) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final r = exchangeRates[currencyNotifier.value] ?? 1.0;
    final amountController = TextEditingController(
      text: NumberFormat('#,###').format((currentLimitBase * r).round()),
    );

    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: isDark ? const Color(0xFF1E1E1E) : Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
        title: Text('Edit Budget: $category', style: TextStyle(color: isDark ? Colors.white : const Color(0xFF0D1C2E), fontWeight: FontWeight.bold)),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('Budget Amount', style: TextStyle(color: isDark ? Colors.grey[400] : Colors.grey[600], fontSize: 13, fontWeight: FontWeight.w600)),
            const SizedBox(height: 8),
            Container(
              decoration: BoxDecoration(
                color: isDark ? Colors.grey[850] : const Color(0xFFF0F4FA),
                borderRadius: BorderRadius.circular(12),
              ),
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: TextField(
                controller: amountController,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                style: TextStyle(color: isDark ? Colors.white : const Color(0xFF0D1C2E), fontSize: 18, fontWeight: FontWeight.bold),
                decoration: InputDecoration(
                  border: InputBorder.none,
                  prefixText: '${currencyNotifier.value} ',
                  prefixStyle: TextStyle(color: isDark ? Colors.white : const Color(0xFF0D1C2E), fontSize: 18, fontWeight: FontWeight.bold),
                  hintText: '0',
                  hintStyle: TextStyle(color: Colors.grey[500]),
                ),
                onChanged: (val) {
                  String raw = val.replaceAll(RegExp(r'[^0-9]'), '');
                  if (raw.isNotEmpty) {
                    try {
                      String formatted = NumberFormat('#,###').format(int.parse(raw));
                      if (val != formatted) {
                        amountController.value = TextEditingValue(
                          text: formatted,
                          selection: TextSelection.collapsed(offset: formatted.length),
                        );
                      }
                    } catch (e) {}
                  }
                },
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text('Cancel', style: TextStyle(color: Colors.grey[500])),
          ),
          ElevatedButton(
            onPressed: () {
              final amountText = amountController.text.replaceAll(RegExp(r'[^0-9]'), '');
              final amount = double.tryParse(amountText);
              if (amount == null || amount <= 0) {
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text('Please enter a valid amount')),
                );
                return;
              }
              final rate = exchangeRates[currencyNotifier.value] ?? 1.0;
              final baseAmount = amount / rate;
              
              setState(() {
                final idx = _budgets.indexWhere((b) => b['category'] == category);
                if (idx != -1) {
                  _budgets[idx]['amount'] = baseAmount;
                }
              });
              _saveBudgets();
              
              _spendingNotifier.resetMonthlyThreshold();
              _spendingNotifier.clearNotifications();
              
              Navigator.pop(ctx);
            },
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFF1960A3),
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
            ),
            child: const Text('Save', style: TextStyle(fontWeight: FontWeight.bold)),
          ),
        ],
      ),
    );
  }

  void _showBudgetOptions({
    required String category,
    required double limitBase,
    required double spentBase,
    required double leftBase,
    required double rate,
    required String currency,
  }) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final primaryBlue = const Color(0xFF0D1C2E);

    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (ctx) => Container(
        decoration: BoxDecoration(
          color: isDark ? const Color(0xFF1E1E1E) : Colors.white,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
        ),
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Center(
              child: Container(
                width: 40, height: 4,
                decoration: BoxDecoration(color: Colors.grey[400], borderRadius: BorderRadius.circular(2)),
              ),
            ),
            const SizedBox(height: 20),
            Text(
              'Budget: $category',
              style: TextStyle(
                color: isDark ? Colors.white : primaryBlue,
                fontWeight: FontWeight.bold,
                fontSize: 18,
              ),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 6),
            Text(
              '$currency ${NumberFormat('#,###').format((limitBase * rate).round())}',
              style: TextStyle(
                color: isDark ? Colors.white : primaryBlue,
                fontWeight: FontWeight.bold,
                fontSize: 22,
              ),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 24),
            ListTile(
              leading: Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: const Color(0xFF1960A3).withOpacity(0.12),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: const Icon(Icons.edit_outlined, color: Color(0xFF1960A3)),
              ),
              title: Text(
                'Edit Budget Limit',
                style: TextStyle(color: isDark ? Colors.white : primaryBlue, fontWeight: FontWeight.bold),
              ),
              trailing: Icon(Icons.chevron_right, color: Colors.grey[400]),
              onTap: () {
                Navigator.pop(ctx);
                _showEditBudgetDialog(category, limitBase);
              },
            ),
            const Divider(),
            ListTile(
              leading: Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: Colors.red.withOpacity(0.12),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: const Icon(Icons.delete_outline, color: Colors.red),
              ),
              title: const Text(
                'Delete Budget',
                style: TextStyle(color: Colors.red, fontWeight: FontWeight.bold),
              ),
              trailing: Icon(Icons.chevron_right, color: Colors.grey[400]),
              onTap: () {
                Navigator.pop(ctx);
                _showDeleteBudgetDialog(category);
              },
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _loadBudgets() async {
    final prefs = await SharedPreferences.getInstance();
    final userId = Supabase.instance.client.auth.currentUser?.id ?? 'default';
    final json = prefs.getString('budgets_$userId');
    if (json != null) {
      final List<dynamic> list = jsonDecode(json);
      setState(() {
        _budgets = list.map((e) => Map<String, dynamic>.from(e)).toList();
      });
    }
    // Load budget start date
    final startDateStr = prefs.getString('budget_start_date_$userId');
    if (startDateStr != null) {
      setState(() {
        _budgetStartDate = DateTime.tryParse(startDateStr);
      });
    }
  }

  Future<void> _saveBudgets() async {
    final prefs = await SharedPreferences.getInstance();
    final userId = Supabase.instance.client.auth.currentUser?.id ?? 'default';
    await prefs.setString('budgets_$userId', jsonEncode(_budgets));
    // Save budget start date
    if (_budgetStartDate != null) {
      await prefs.setString('budget_start_date_$userId', _budgetStartDate!.toIso8601String());
    }
  }

  void _addBudget(String category, double amount) {
    setState(() {
      _budgets.add({'category': category, 'amount': amount});
      // Set budget start date to now when creating a new budget
      _budgetStartDate = DateTime.now();
    });
    _saveBudgets();
    // Reset spending notifications to match new budget period
    _spendingNotifier.resetMonthlyThreshold();
    _spendingNotifier.clearNotifications();
  }

  void _removeBudget(String category) {
    setState(() {
      _budgets.removeWhere((b) => b['category'] == category);
    });
    _saveBudgets();
  }

  Future<void> _syncFromAiPlanner() async {
    final plan = await SupabaseHelper().getLatestBudgetPlan();
    if (plan == null) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('No AI Planner data found. Generate a plan first in the AI Planner tab.'),
          behavior: SnackBarBehavior.floating,
        ),
      );
      return;
    }

    final double income = (plan['income'] as num).toDouble();
    final double savingGoal = (plan['saving_goal'] as num).toDouble();
    final double spending = income - savingGoal;
    final String recommendation = plan['recommendation'] ?? '';

    if (spending <= 0) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Saving goal exceeds income. No spending budget available.'),
          behavior: SnackBarBehavior.floating,
        ),
      );
      return;
    }

    // Parse AI recommendation percentages
    double foodMult = 0.4;
    double transportMult = 0.2;
    double othersMult = 0.4;

    double foodAmount = spending * foodMult;
    double transportAmount = spending * transportMult;
    double othersAmount = spending * othersMult;

    if (recommendation.isNotEmpty && recommendation != 'DEMO') {
      try {
        String cleanJson = recommendation;
        int firstBrace = cleanJson.indexOf('{');
        int lastBrace = cleanJson.lastIndexOf('}');
        if (firstBrace != -1 && lastBrace != -1) {
          cleanJson = cleanJson.substring(firstBrace, lastBrace + 1);
        }
        final parsed = jsonDecode(cleanJson.trim()) as Map<String, dynamic>;

        double getMultiplier(dynamic val, double fallback) {
          if (val == null) return fallback;
          double v = (val as num).toDouble();
          if (v > 1) return v / 100;
          return v;
        }

        foodMult = getMultiplier(parsed['food_percent'], 0.4);
        transportMult = getMultiplier(parsed['transport_percent'], 0.2);
        othersMult = getMultiplier(parsed['others_percent'], 0.4);

        double getCategoryAmount(String key, double multiplier) {
          if (parsed.containsKey('${key}_amount')) {
            return (parsed['${key}_amount'] as num).toDouble();
          }
          return spending * multiplier;
        }

        foodAmount = getCategoryAmount('food', foodMult);
        transportAmount = getCategoryAmount('transport', transportMult);
        othersAmount = getCategoryAmount('others', othersMult);
      } catch (e) {
        debugPrint('Sync: Failed to parse AI recommendation, using defaults: $e');
      }
    }

    if (!mounted) return;

    final isDark = Theme.of(context).brightness == Brightness.dark;
    final currency = currencyNotifier.value;
    final rate = exchangeRates[currency] ?? 1.0;

    // Show confirmation dialog with breakdown
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: isDark ? const Color(0xFF1E1E1E) : Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
        title: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: const Color(0xFF1960A3).withOpacity(0.1),
                borderRadius: BorderRadius.circular(12),
              ),
              child: const Icon(Icons.auto_awesome, color: Color(0xFF1960A3), size: 24),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                'Sync from AI Planner',
                style: TextStyle(
                  color: isDark ? Colors.white : const Color(0xFF0D1C2E),
                  fontWeight: FontWeight.bold,
                  fontSize: 18,
                ),
              ),
            ),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  colors: isDark
                      ? [const Color(0xFF1A365D), const Color(0xFF0F172A)]
                      : [const Color(0xFF1E40AF), const Color(0xFF3B82F6)],
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                ),
                borderRadius: BorderRadius.circular(16),
              ),
              child: Column(
                children: [
                  Text('Total Spending Budget', style: TextStyle(color: Colors.blue.shade100, fontSize: 11, fontWeight: FontWeight.w600)),
                  const SizedBox(height: 4),
                  Text(
                    '$currency ${NumberFormat('#,###').format((spending * rate).round())}',
                    style: const TextStyle(color: Colors.white, fontSize: 24, fontWeight: FontWeight.bold),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
            Text('Budget Breakdown', style: TextStyle(color: isDark ? Colors.grey[400] : Colors.grey[600], fontSize: 12, fontWeight: FontWeight.w600)),
            const SizedBox(height: 12),
            _buildSyncPreviewRow(Icons.restaurant, 'Food', foodAmount * rate, Colors.orange, isDark, currency),
            const SizedBox(height: 8),
            _buildSyncPreviewRow(Icons.directions_bus, 'Transport', transportAmount * rate, Colors.blue, isDark, currency),
            const SizedBox(height: 8),
            _buildSyncPreviewRow(Icons.shopping_bag, 'Other', othersAmount * rate, Colors.green, isDark, currency),
            const SizedBox(height: 16),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: isDark ? Colors.amber.withOpacity(0.1) : Colors.amber.withOpacity(0.08),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: Colors.amber.withOpacity(0.3)),
              ),
              child: Row(
                children: [
                  Icon(Icons.info_outline, color: Colors.amber[700], size: 18),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'This will replace existing Food, Transport, and Other budgets.',
                      style: TextStyle(color: isDark ? Colors.amber[200] : Colors.amber[800], fontSize: 11),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text('Cancel', style: TextStyle(color: Colors.grey[500])),
          ),
          ElevatedButton.icon(
            onPressed: () => Navigator.pop(ctx, true),
            icon: const Icon(Icons.sync, size: 18),
            label: const Text('Sync Now', style: TextStyle(fontWeight: FontWeight.bold)),
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFF1960A3),
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
            ),
          ),
        ],
      ),
    );

    if (confirmed != true) return;

    // Apply: replace Food, Transport, Other budgets
    setState(() {
      _budgets.removeWhere((b) {
        final cat = b['category'] as String;
        return cat == 'Food' || cat == 'Transport' || cat == 'Other';
      });
      _budgets.addAll([
        {'category': 'Food', 'amount': foodAmount},
        {'category': 'Transport', 'amount': transportAmount},
        {'category': 'Other', 'amount': othersAmount},
      ]);
      // Reset budget start date when syncing from AI Planner
      _budgetStartDate = DateTime.now();
    });
    _saveBudgets();
    // Reset spending notifications to match new budget period
    _spendingNotifier.resetMonthlyThreshold();
    _spendingNotifier.clearNotifications();

    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Row(
          children: const [
            Icon(Icons.check_circle, color: Colors.white, size: 20),
            SizedBox(width: 8),
            Text('Budget synced from AI Planner!'),
          ],
        ),
        backgroundColor: const Color(0xFF2E7D32),
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
    );
  }

  Widget _buildSyncPreviewRow(IconData icon, String label, double amount, Color color, bool isDark, String currency) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF2A2A3A) : const Color(0xFFF8F9FF),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: color.withOpacity(0.1),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Icon(icon, color: color, size: 20),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Text(label, style: TextStyle(color: isDark ? Colors.white : const Color(0xFF0D1C2E), fontWeight: FontWeight.w600, fontSize: 14)),
          ),
          Text(
            '$currency ${NumberFormat('#,###').format(amount.round())}',
            style: TextStyle(color: color, fontWeight: FontWeight.bold, fontSize: 15),
          ),
        ],
      ),
    );
  }

  Widget _buildProfileTab() {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final email = Supabase.instance.client.auth.currentUser?.email ?? 'User';
    
    return SingleChildScrollView(
      physics: const AlwaysScrollableScrollPhysics(parent: BouncingScrollPhysics()),
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('Profile', style: TextStyle(color: isDark ? Colors.white : const Color(0xFF0D1C2E), fontSize: 24, fontWeight: FontWeight.bold)),
          const SizedBox(height: 24),
          Container(
            decoration: BoxDecoration(
              color: isDark ? const Color(0xFF1E1E1E) : Colors.white,
              borderRadius: BorderRadius.circular(24),
              boxShadow: [if (!isDark) BoxShadow(color: Colors.black.withOpacity(0.05), blurRadius: 20, offset: const Offset(0, 4))],
            ),
            padding: const EdgeInsets.all(24),
            child: Column(
              children: [
                CircleAvatar(
                  backgroundColor: isDark ? Colors.grey[800] : const Color(0xFFD3E4FF),
                  radius: 40,
                  child: Icon(Icons.person, size: 40, color: isDark ? Colors.blue.shade200 : const Color(0xFF1960A3)),
                ),
                const SizedBox(height: 16),
                Text(email, style: TextStyle(color: isDark ? Colors.white : const Color(0xFF0D1C2E), fontSize: 18, fontWeight: FontWeight.bold)),
                const SizedBox(height: 4),
                const Text('Pro Member', style: TextStyle(color: Color(0xFF1960A3), fontSize: 14, fontWeight: FontWeight.w600)),
              ],
            ),
          ),
          const SizedBox(height: 24),
          _buildProfileOption(Icons.settings, 'Settings', () {
            Navigator.push(context, MaterialPageRoute(builder: (context) => const SettingPage()));
          }),
          _buildProfileOption(Icons.help_outline, 'Help & Support', () {}),
          _buildProfileOption(Icons.security, 'Security', () {}),
          const SizedBox(height: 24),
          ElevatedButton.icon(
            onPressed: () async {
              await Supabase.instance.client.auth.signOut();
              if (!mounted) return;
              Navigator.of(context).pushAndRemoveUntil(MaterialPageRoute(builder: (context) => const LoginPage()), (route) => false);
            },
            icon: const Icon(Icons.logout, color: Colors.white),
            label: const Text('Logout', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 16)),
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFFBA1A1A),
              padding: const EdgeInsets.symmetric(vertical: 16),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
            ),
          ),
          const SizedBox(height: 80),
        ],
      ),
    );
  }

  Widget _buildProfileOption(IconData icon, String title, VoidCallback onTap) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return GestureDetector(
      onTap: onTap,
      child: Container(
        margin: const EdgeInsets.only(bottom: 12),
        decoration: BoxDecoration(
          color: isDark ? const Color(0xFF1E1E1E) : Colors.white,
          borderRadius: BorderRadius.circular(16),
          boxShadow: [if (!isDark) BoxShadow(color: Colors.black.withOpacity(0.02), blurRadius: 10, offset: const Offset(0, 2))],
        ),
        padding: const EdgeInsets.all(16),
        child: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(color: isDark ? Colors.grey[800] : const Color(0xFFF0F4FA), borderRadius: BorderRadius.circular(8)),
              child: Icon(icon, color: isDark ? Colors.grey[300] : const Color(0xFF43474E), size: 20),
            ),
            const SizedBox(width: 16),
            Expanded(child: Text(title, style: TextStyle(color: isDark ? Colors.white : const Color(0xFF0D1C2E), fontSize: 16, fontWeight: FontWeight.w500))),
            Icon(Icons.chevron_right, color: isDark ? Colors.grey[600] : Colors.grey[400]),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<String>(
      valueListenable: currencyNotifier,
      builder: (context, currencyValue, child) {
        final isDark = Theme.of(context).brightness == Brightness.dark;
        
        String displayName = 'WealthTrack';
        final currentUserEmail = Supabase.instance.client.auth.currentUser?.email;
        if (currentUserEmail != null && currentUserEmail.contains('@')) {
          final namePart = currentUserEmail.split('@')[0];
          if (namePart.isNotEmpty) {
            displayName = namePart[0].toUpperCase() + namePart.substring(1);
          }
        }

        return Scaffold(
          backgroundColor: isDark ? const Color(0xFF121212) : const Color(0xFFF8F9FF),
          drawer: Drawer(
            child: ListView(
              padding: EdgeInsets.zero,
              children: [
                DrawerHeader(
                  decoration: const BoxDecoration(color: Color(0xFF1960A3)),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: [
                      const CircleAvatar(
                        backgroundColor: Colors.white,
                        radius: 30,
                        child: Icon(Icons.person, size: 35, color: Color(0xFF1960A3)),
                      ),
                      const SizedBox(height: 12),
                      Text(
                        Supabase.instance.client.auth.currentUser?.email ?? 'User',
                        style: const TextStyle(color: Colors.white, fontSize: 16),
                      ),
                    ],
                  ),
                ),
                ListTile(
                  leading: const Icon(Icons.settings),
                  title: const Text('Settings'),
                  onTap: () {
                    Navigator.pop(context);
                    Navigator.push(context, MaterialPageRoute(builder: (context) => const SettingPage()));
                  },
                ),
                const Divider(),
                ListTile(
                  leading: const Icon(Icons.logout, color: Colors.red),
                  title: const Text('Logout', style: TextStyle(color: Colors.red)),
                  onTap: () async {
                    await Supabase.instance.client.auth.signOut();
                    if (!context.mounted) return;
                    Navigator.of(context).pushAndRemoveUntil(MaterialPageRoute(builder: (context) => const LoginPage()), (route) => false);
                  },
                ),
              ],
            ),
          ),
          appBar: AppBar(
            backgroundColor: isDark ? const Color(0xFF121212).withOpacity(0.8) : Colors.white.withOpacity(0.8),
            elevation: 0,
            scrolledUnderElevation: 0,
            flexibleSpace: ClipRect(
              child: BackdropFilter(
                filter: ImageFilter.blur(sigmaX: 10, sigmaY: 10),
                child: Container(color: Colors.transparent),
              ),
            ),
            leading: Builder(
              builder: (context) => GestureDetector(
                onTap: () => Scaffold.of(context).openDrawer(),
                child: Container(
                  margin: const EdgeInsets.all(8.0),
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    border: Border.all(color: const Color(0xFFD3E4FF), width: 2),
                    color: const Color(0xFFD6E3FF),
                  ),
                  child: const Icon(Icons.person, color: Color(0xFF1960A3)),
                ),
              ),
            ),
            title: Text(
              displayName,
              style: TextStyle(
                color: isDark ? Colors.blue.shade200 : const Color(0xFF002045),
                fontWeight: FontWeight.bold,
                fontSize: 20,
                letterSpacing: -0.5,
              ),
            ),
            actions: [
              ValueListenableBuilder<List<SpendingAlert>>(
                valueListenable: _spendingNotifier.notifications,
                builder: (context, alerts, _) {
                  return Stack(
                    children: [
                      IconButton(
                        icon: Icon(Icons.notifications_none, color: isDark ? Colors.blue.shade200 : const Color(0xFF002045)),
                        onPressed: _showNotificationPanel,
                      ),
                      if (alerts.isNotEmpty)
                        Positioned(
                          right: 8,
                          top: 8,
                          child: Container(
                            width: 18,
                            height: 18,
                            decoration: BoxDecoration(
                              color: const Color(0xFFEF5350),
                              shape: BoxShape.circle,
                              border: Border.all(color: isDark ? const Color(0xFF121212) : Colors.white, width: 2),
                            ),
                            child: Center(
                              child: Text(
                                alerts.length > 9 ? '9+' : '${alerts.length}',
                                style: const TextStyle(color: Colors.white, fontSize: 9, fontWeight: FontWeight.bold),
                              ),
                            ),
                          ),
                        ),
                    ],
                  );
                },
              ),
            ],
          ),
          floatingActionButton: _bottomNavIndex == 1
              ? FloatingActionButton(
                  onPressed: () async {
                    final result = await Navigator.push(
                        context, MaterialPageRoute(builder: (_) => const AddWalletPage()));
                    if (result == true) setState(() {});
                  },
                  backgroundColor: const Color(0xFF1960A3),
                  child: const Icon(Icons.add, color: Colors.white),
                )
              : null,
          body: SafeArea(
            child: IndexedStack(
              index: _bottomNavIndex,
              children: [
                _buildOverviewTab(),
                _buildWalletTab(),
                _buildBudgetTab(),
                const AiPlannerTab(),
                _buildProfileTab(),
              ],
            ),
          ),
          extendBody: true,
          bottomNavigationBar: Container(
            decoration: BoxDecoration(
              color: isDark ? const Color(0xFF1E1E1E) : Colors.white,
              borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
              boxShadow: [
                if (!isDark) BoxShadow(color: Colors.black.withOpacity(0.05), blurRadius: 20, offset: const Offset(0, -4)),
              ],
            ),
            child: SafeArea(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
                child: BottomNavigationBar(
                  elevation: 0,
                  backgroundColor: Colors.transparent,
                  type: BottomNavigationBarType.fixed,
                  currentIndex: _bottomNavIndex,
                  selectedItemColor: const Color(0xFF1960A3),
                  unselectedItemColor: isDark ? Colors.grey[600] : Colors.grey[400],
                  selectedLabelStyle: const TextStyle(fontWeight: FontWeight.w600, fontSize: 11),
                  unselectedLabelStyle: const TextStyle(fontWeight: FontWeight.w500, fontSize: 11),
                  onTap: (index) => setState(() => _bottomNavIndex = index),
                  items: const [
                    BottomNavigationBarItem(icon: Icon(Icons.dashboard_rounded), label: 'Overview'),
                    BottomNavigationBarItem(icon: Icon(Icons.account_balance_wallet_rounded), label: 'Wallet'),
                    BottomNavigationBarItem(icon: Icon(Icons.account_balance_rounded), label: 'Budget'),
                    BottomNavigationBarItem(icon: Icon(Icons.auto_awesome), label: 'AI Planner'),
                    BottomNavigationBarItem(icon: Icon(Icons.person_rounded), label: 'Profile'),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

// Custom gauge painter for the budget arc visualization
class _BudgetGaugePainter extends CustomPainter {
  final double ratio; // 0.0 to 1.5 (can overshoot)
  final bool isDark;

  _BudgetGaugePainter({required this.ratio, required this.isDark});

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height - 10);
    final radius = size.width / 2 - 20;

    // Background arc
    final bgPaint = Paint()
      ..color = isDark ? const Color(0xFF333333) : const Color(0xFFE0E0E0)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 14
      ..strokeCap = StrokeCap.round;

    canvas.drawArc(
      Rect.fromCircle(center: center, radius: radius),
      math.pi,
      math.pi,
      false,
      bgPaint,
    );

    // Value arc with gradient
    final clampedRatio = ratio.clamp(0.0, 1.0);
    if (clampedRatio > 0) {
      final sweepAngle = math.pi * clampedRatio;

      // Color transitions: green -> yellow -> orange -> red
      Color arcColor;
      if (ratio <= 0.5) {
        arcColor = Color.lerp(const Color(0xFF2E7D32), const Color(0xFFFFC107), ratio / 0.5)!;
      } else if (ratio <= 0.75) {
        arcColor = Color.lerp(const Color(0xFFFFC107), const Color(0xFFFF9800), (ratio - 0.5) / 0.25)!;
      } else {
        arcColor = Color.lerp(const Color(0xFFFF9800), const Color(0xFFD32F2F), ((ratio - 0.75) / 0.25).clamp(0.0, 1.0))!;
      }

      final valuePaint = Paint()
        ..color = arcColor
        ..style = PaintingStyle.stroke
        ..strokeWidth = 14
        ..strokeCap = StrokeCap.round;

      canvas.drawArc(
        Rect.fromCircle(center: center, radius: radius),
        math.pi,
        sweepAngle,
        false,
        valuePaint,
      );

      // Needle indicator dot
      final needleAngle = math.pi + sweepAngle;
      final dotX = center.dx + radius * math.cos(needleAngle);
      final dotY = center.dy + radius * math.sin(needleAngle);
      canvas.drawCircle(
        Offset(dotX, dotY),
        8,
        Paint()..color = arcColor,
      );
      canvas.drawCircle(
        Offset(dotX, dotY),
        4,
        Paint()..color = Colors.white,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _BudgetGaugePainter oldDelegate) {
    return oldDelegate.ratio != ratio || oldDelegate.isDark != isDark;
  }
}
