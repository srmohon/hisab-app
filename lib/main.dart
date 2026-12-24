import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:intl/intl.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:timezone/data/latest_all.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

// ---------------------------------------------------------------------------
// Hisab App v2 (offline)
// - Earning / Costing hisab (ager motoi)
// - bKash / Cash balance alada
// - Project Orders: price, advance, due, delivery date, equipment cost, profit
// - Delivery er age protidin phone notification (koydays left)
// Sob data phone ei thake (shared_preferences), internet lage na.
// ---------------------------------------------------------------------------

final NumberFormat takaFmt = NumberFormat('#,##0', 'en_US');
String taka(num v) => '৳${takaFmt.format(v)}';
String dateStr(DateTime d) => DateFormat('dd MMM yyyy').format(d);

// ------------------------------- Models ------------------------------------

class Txn {
  String id;
  String type; // income | expense
  double amount;
  String category;
  String note;
  String method; // bKash | Cash | Nagad | Rocket | Dutch Bangla Bank
  DateTime date;

  Txn({
    required this.id,
    required this.type,
    required this.amount,
    required this.category,
    required this.note,
    required this.method,
    required this.date,
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'type': type,
        'amount': amount,
        'category': category,
        'note': note,
        'method': method,
        'date': date.toIso8601String(),
      };

  factory Txn.fromJson(Map<String, dynamic> j) => Txn(
        id: j['id'] as String,
        type: j['type'] as String,
        amount: (j['amount'] as num).toDouble(),
        category: (j['category'] ?? '') as String,
        note: (j['note'] ?? '') as String,
        method: (j['method'] ?? 'Cash') as String,
        date: DateTime.parse(j['date'] as String),
      );
}

class ProjectExpense {
  String id;
  String item; // equipment / khoroch er naam
  double price;

  ProjectExpense({required this.id, required this.item, required this.price});

  Map<String, dynamic> toJson() => {'id': id, 'item': item, 'price': price};

  factory ProjectExpense.fromJson(Map<String, dynamic> j) => ProjectExpense(
        id: j['id'] as String,
        item: (j['item'] ?? '') as String,
        price: (j['price'] as num).toDouble(),
      );
}

class Project {
  String id;
  String name;
  String customer;
  double price; // full project price
  double advance; // advance joto dise
  DateTime deliveryDate;
  bool delivered;
  List<ProjectExpense> expenses;

  Project({
    required this.id,
    required this.name,
    required this.customer,
    required this.price,
    required this.advance,
    required this.deliveryDate,
    this.delivered = false,
    List<ProjectExpense>? expenses,
  }) : expenses = expenses ?? [];

  double get due => price - advance;
  double get totalCost =>
      expenses.fold(0.0, (sum, e) => sum + e.price);
  double get profit => price - totalCost;

  int get daysLeft {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final dueDay =
        DateTime(deliveryDate.year, deliveryDate.month, deliveryDate.day);
    return dueDay.difference(today).inDays;
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'customer': customer,
        'price': price,
        'advance': advance,
        'deliveryDate': deliveryDate.toIso8601String(),
        'delivered': delivered,
        'expenses': expenses.map((e) => e.toJson()).toList(),
      };

  factory Project.fromJson(Map<String, dynamic> j) => Project(
        id: j['id'] as String,
        name: (j['name'] ?? '') as String,
        customer: (j['customer'] ?? '') as String,
        price: (j['price'] as num).toDouble(),
        advance: (j['advance'] as num?)?.toDouble() ?? 0,
        deliveryDate: DateTime.parse(j['deliveryDate'] as String),
        delivered: (j['delivered'] ?? false) as bool,
        expenses: ((j['expenses'] ?? []) as List)
            .map((e) => ProjectExpense.fromJson(e as Map<String, dynamic>))
            .toList(),
      );
}

// ------------------------------ Storage ------------------------------------

class Store {
  static const _txnKey = 'hisab_txns_v2';
  static const _projKey = 'hisab_projects_v2';

  static Future<List<Txn>> loadTxns() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_txnKey);
    if (raw == null || raw.isEmpty) return [];
    final list = jsonDecode(raw) as List;
    return list
        .map((e) => Txn.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  static Future<void> saveTxns(List<Txn> txns) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
        _txnKey, jsonEncode(txns.map((t) => t.toJson()).toList()));
  }

  static Future<List<Project>> loadProjects() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_projKey);
    if (raw == null || raw.isEmpty) return [];
    final list = jsonDecode(raw) as List;
    return list
        .map((e) => Project.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  static Future<void> saveProjects(List<Project> projects) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
        _projKey, jsonEncode(projects.map((p) => p.toJson()).toList()));
  }
}

// ---------------------------- Notifications --------------------------------
// Prottek active project er jonno protidin sokal 9 tay notification:
// "Project delivery dite X days left". App khulle schedule refresh hoy,
// tai din er hisab sobsomoy thik thake.

class Notify {
  static final FlutterLocalNotificationsPlugin _plugin =
      FlutterLocalNotificationsPlugin();

  static Future<void> init() async {
    tzdata.initializeTimeZones();
    const android = AndroidInitializationSettings('@mipmap/ic_launcher');
    const settings = InitializationSettings(android: android);
    await _plugin.initialize(settings);
    final androidImpl = _plugin.resolvePlatformSpecificImplementation<
        AndroidFlutterLocalNotificationsPlugin>();
    await androidImpl?.requestNotificationsPermission();
  }

  static int _idFor(Project p) => p.id.hashCode & 0x7fffffff;

  static Future<void> refreshAll(List<Project> projects) async {
    await _plugin.cancelAll();
    for (final p in projects) {
      if (p.delivered || p.daysLeft < 0) continue;
      await _scheduleDaily(p);
    }
  }

  static Future<void> _scheduleDaily(Project p) async {
    final now = tz.TZDateTime.now(tz.local);
    var when = tz.TZDateTime(tz.local, now.year, now.month, now.day, 9);
    if (when.isBefore(now)) when = when.add(const Duration(days: 1));

    final days = p.daysLeft;
    final body = days == 0
        ? 'Delivery is today! Due: ${taka(p.due)}'
        : '$days days left for delivery (${dateStr(p.deliveryDate)}). Due: ${taka(p.due)}';

    const details = NotificationDetails(
      android: AndroidNotificationDetails(
        'project_delivery',
        'Project Delivery Reminder',
        channelDescription: 'Project delivery countdown reminders',
        importance: Importance.high,
        priority: Priority.high,
      ),
    );

    await _plugin.zonedSchedule(
      _idFor(p),
      'Project: ${p.name}',
      body,
      when,
      details,
      androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
      uiLocalNotificationDateInterpretation:
          UILocalNotificationDateInterpretation.absoluteTime,
      matchDateTimeComponents: DateTimeComponents.time, // protidin 9 tay
    );
  }
}

// -------------------------------- App --------------------------------------

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Notify.init();
  runApp(const HisabApp());
}

class HisabApp extends StatelessWidget {
  const HisabApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Hisab App',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        useMaterial3: true,
        colorSchemeSeed: const Color(0xFF1565C0),
        scaffoldBackgroundColor: const Color(0xFFF6F8FB),
        // Card style default Material 3 (clean, halka)
      ),
      home: const HomePage(),
    );
  }
}

class HomePage extends StatefulWidget {
  const HomePage({super.key});

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  int _page = 0; // 0 Dashboard, 1 Hisab, 2 Projects
  List<Txn> _txns = [];
  List<Project> _projects = [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    _txns = await Store.loadTxns();
    _projects = await Store.loadProjects();
    _txns.sort((a, b) => b.date.compareTo(a.date));
    _projects.sort((a, b) => a.deliveryDate.compareTo(b.deliveryDate));
    await Notify.refreshAll(_projects);
    if (mounted) setState(() => _loading = false);
  }

  Future<void> _saveTxns() async {
    _txns.sort((a, b) => b.date.compareTo(a.date));
    await Store.saveTxns(_txns);
    if (mounted) setState(() {});
  }

  Future<void> _saveProjects() async {
    _projects.sort((a, b) => a.deliveryDate.compareTo(b.deliveryDate));
    await Store.saveProjects(_projects);
    await Notify.refreshAll(_projects);
    if (mounted) setState(() {});
  }

  double get _income => _txns
      .where((t) => t.type == 'income')
      .fold(0.0, (s, t) => s + t.amount);
  double get _expense => _txns
      .where((t) => t.type == 'expense')
      .fold(0.0, (s, t) => s + t.amount);
  double get _balance => _income - _expense;

  double _methodBalance(String method) => _txns
      .where((t) => t.method == method)
      .fold(0.0, (s, t) => s + (t.type == 'income' ? t.amount : -t.amount));

  @override
  Widget build(BuildContext context) {
    final titles = ['Dashboard', 'Accounts', 'Project Orders'];
    return Scaffold(
      appBar: AppBar(title: Text(titles[_page])),
      drawer: Drawer(
        child: SafeArea(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const DrawerHeader(
                decoration: BoxDecoration(color: Color(0xFF1565C0)),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    Text('Hisab App',
                        style: TextStyle(
                            color: Colors.white,
                            fontSize: 24,
                            fontWeight: FontWeight.bold)),
                    Text('ArmoNex • Offline Accounts',
                        style: TextStyle(color: Colors.white70)),
                  ],
                ),
              ),
              _drawerItem(Icons.dashboard, 'Dashboard', 0),
              _drawerItem(Icons.receipt_long, 'Accounts (Earning / Costing)', 1),
              _drawerItem(Icons.assignment, 'Project Orders', 2),
              const Spacer(),
              const Padding(
                padding: EdgeInsets.all(16),
                child: Text('All data stays on your phone.\nNo internet needed.',
                    style: TextStyle(color: Colors.grey, fontSize: 12)),
              ),
            ],
          ),
        ),
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : IndexedStack(
              index: _page,
              children: [
                _dashboard(),
                _hisabPage(),
                _projectsPage(),
              ],
            ),
      floatingActionButton: _page == 0
          ? null
          : FloatingActionButton.extended(
              onPressed: _page == 1 ? _addTxnDialog : _addProjectDialog,
              icon: const Icon(Icons.add),
              label: Text(_page == 1 ? 'Add Entry' : 'Add Project'),
            ),
    );
  }

  Widget _drawerItem(IconData icon, String label, int page) {
    return ListTile(
      leading: Icon(icon,
          color: _page == page ? const Color(0xFF1565C0) : null),
      title: Text(label,
          style: TextStyle(
              fontWeight: _page == page ? FontWeight.bold : null)),
      selected: _page == page,
      onTap: () {
        setState(() => _page = page);
        Navigator.pop(context);
      },
    );
  }

  // ----------------------------- Dashboard ---------------------------------

  Widget _dashboard() {
    final active =
        _projects.where((p) => !p.delivered).toList();
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Card(
          color: const Color(0xFF1565C0),
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('Total Balance',
                    style: TextStyle(color: Colors.white70)),
                Text(taka(_balance),
                    style: const TextStyle(
                        color: Colors.white,
                        fontSize: 32,
                        fontWeight: FontWeight.bold)),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                        child: Text('Income: ${taka(_income)}',
                            style: const TextStyle(color: Colors.white))),
                    Expanded(
                        child: Text('Cost: ${taka(_expense)}',
                            style: const TextStyle(color: Colors.white))),
                  ],
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),
        const Text('Where your money is',
            style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
        const SizedBox(height: 8),
        GridView.count(
          crossAxisCount: 2,
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          mainAxisSpacing: 12,
          crossAxisSpacing: 12,
          childAspectRatio: 2.4,
          children: [
            _methodCard('bKash', Icons.phone_android),
            _methodCard('Cash', Icons.payments),
            _methodCard('Nagad', Icons.phone_iphone),
            _methodCard('Rocket', Icons.rocket_launch),
            _methodCard('Dutch Bangla Bank', Icons.account_balance),
          ],
        ),
        const SizedBox(height: 20),
        const Text('Upcoming deliveries',
            style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
        const SizedBox(height: 8),
        if (active.isEmpty)
          const Card(
            child: Padding(
              padding: EdgeInsets.all(16),
              child: Text('No active projects.'),
            ),
          )
        else
          ...active.take(5).map((p) => Card(
                child: ListTile(
                  leading: const Icon(Icons.assignment,
                      color: Color(0xFF1565C0)),
                  title: Text(p.name),
                  subtitle: Text(
                      '${p.customer} • ${dateStr(p.deliveryDate)} • Due ${taka(p.due)}'),
                  trailing: _daysChip(p),
                  onTap: () => _openProject(p),
                ),
              )),
      ],
    );
  }

  Widget _methodCard(String method, IconData icon) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icon, color: const Color(0xFF1565C0)),
            const SizedBox(height: 8),
            Text(method, style: const TextStyle(color: Colors.grey)),
            Text(taka(_methodBalance(method)),
                style: const TextStyle(
                    fontSize: 20, fontWeight: FontWeight.bold)),
          ],
        ),
      ),
    );
  }

  Widget _daysChip(Project p) {
    final d = p.daysLeft;
    final color = d < 0
        ? Colors.red
        : d <= 2
            ? Colors.orange
            : Colors.green;
    final text = d < 0
        ? '${-d} days late'
        : d == 0
            ? 'Ajkei'
            : '$d days left';
    return Chip(
      label: Text(text, style: const TextStyle(color: Colors.white)),
      backgroundColor: color,
      visualDensity: VisualDensity.compact,
    );
  }

  // ------------------------------- Hisab -----------------------------------

  Widget _hisabPage() {
    if (_txns.isEmpty) {
      return const Center(
          child: Text('No entries yet.\nTap + Add Entry below.',
              textAlign: TextAlign.center));
    }
    return ListView.builder(
      padding: const EdgeInsets.all(12),
      itemCount: _txns.length,
      itemBuilder: (context, i) {
        final t = _txns[i];
        final income = t.type == 'income';
        return Card(
          child: ListTile(
            leading: CircleAvatar(
              backgroundColor:
                  income ? Colors.green.shade100 : Colors.red.shade100,
              child: Icon(income ? Icons.arrow_downward : Icons.arrow_upward,
                  color: income ? Colors.green : Colors.red),
            ),
            title: Text(t.note.isEmpty ? t.category : t.note),
            subtitle:
                Text('${t.category} • ${t.method} • ${dateStr(t.date)}'),
            trailing: Text('${income ? '+' : '-'}${taka(t.amount)}',
                style: TextStyle(
                    fontWeight: FontWeight.bold,
                    color: income ? Colors.green : Colors.red)),
            onLongPress: () async {
              final ok = await _confirm('Delete this entry?');
              if (ok) {
                _txns.remove(t);
                await _saveTxns();
              }
            },
          ),
        );
      },
    );
  }

  Future<void> _addTxnDialog() async {
    String type = 'income';
    String method = 'bKash';
    final amountCtrl = TextEditingController();
    final categoryCtrl = TextEditingController();
    final noteCtrl = TextEditingController();
    DateTime date = DateTime.now();

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AlertDialog(
          title: const Text('Add Entry'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                SegmentedButton<String>(
                  segments: const [
                    ButtonSegment(value: 'income', label: Text('Income')),
                    ButtonSegment(value: 'expense', label: Text('Cost')),
                  ],
                  selected: {type},
                  onSelectionChanged: (s) =>
                      setLocal(() => type = s.first),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: amountCtrl,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(
                      labelText: 'Taka', border: OutlineInputBorder()),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: categoryCtrl,
                  decoration: const InputDecoration(
                      labelText: 'Category (Food, Customer Order...)',
                      border: OutlineInputBorder()),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: noteCtrl,
                  decoration: const InputDecoration(
                      labelText: 'Note', border: OutlineInputBorder()),
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                  value: method,
                  decoration: const InputDecoration(
                      labelText: 'Payment', border: OutlineInputBorder()),
                  items: ['bKash', 'Cash', 'Nagad', 'Rocket', 'Dutch Bangla Bank']
                      .map((m) => DropdownMenuItem(value: m, child: Text(m)))
                      .toList(),
                  onChanged: (v) => setLocal(() => method = v ?? 'Cash'),
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(child: Text('Date: ${dateStr(date)}')),
                    TextButton(
                      onPressed: () async {
                        final picked = await showDatePicker(
                          context: ctx,
                          initialDate: date,
                          firstDate: DateTime(2020),
                          lastDate: DateTime(2100),
                        );
                        if (picked != null) setLocal(() => date = picked);
                      },
                      child: const Text('Bodlao'),
                    ),
                  ],
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text('Cancel')),
            FilledButton(
                onPressed: () => Navigator.pop(ctx, true),
                child: const Text('Save')),
          ],
        ),
      ),
    );

    if (ok != true) return;
    final amount = double.tryParse(amountCtrl.text.trim()) ?? 0;
    if (amount <= 0) return;
    _txns.add(Txn(
      id: DateTime.now().microsecondsSinceEpoch.toString(),
      type: type,
      amount: amount,
      category:
          categoryCtrl.text.trim().isEmpty ? 'Other' : categoryCtrl.text.trim(),
      note: noteCtrl.text.trim(),
      method: method,
      date: date,
    ));
    await _saveTxns();
  }

  // ------------------------------ Projects ---------------------------------

  Widget _projectsPage() {
    if (_projects.isEmpty) {
      return const Center(
          child: Text('No project orders yet.\nTap + Add Project below.',
              textAlign: TextAlign.center));
    }
    return ListView.builder(
      padding: const EdgeInsets.all(12),
      itemCount: _projects.length,
      itemBuilder: (context, i) {
        final p = _projects[i];
        return Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(p.name,
                          style: const TextStyle(
                              fontSize: 17, fontWeight: FontWeight.bold)),
                    ),
                    if (p.delivered)
                      const Chip(
                          label: Text('Delivered',
                              style: TextStyle(color: Colors.white)),
                          backgroundColor: Colors.grey,
                          visualDensity: VisualDensity.compact)
                    else
                      _daysChip(p),
                  ],
                ),
                Text('${p.customer} • Delivery: ${dateStr(p.deliveryDate)}',
                    style: const TextStyle(color: Colors.grey)),
                const Divider(),
                _row('Full price', taka(p.price)),
                _row('Advance', taka(p.advance)),
                _row('Due (to receive)', taka(p.due), bold: true),
                _row('Project cost', taka(p.totalCost)),
                _row('Profit', taka(p.profit),
                    bold: true,
                    color: p.profit >= 0 ? Colors.green : Colors.red),
                const SizedBox(height: 8),
                Align(
                  alignment: Alignment.centerRight,
                  child: FilledButton.tonal(
                    onPressed: () => _openProject(p),
                    child: const Text('Details / Expenses'),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _row(String label, String value,
      {bool bold = false, Color? color}) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(label),
          Text(value,
              style: TextStyle(
                  fontWeight: bold ? FontWeight.bold : null, color: color)),
        ],
      ),
    );
  }

  Future<void> _addProjectDialog() async {
    final nameCtrl = TextEditingController();
    final customerCtrl = TextEditingController();
    final priceCtrl = TextEditingController();
    final advanceCtrl = TextEditingController();
    DateTime delivery = DateTime.now().add(const Duration(days: 7));

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AlertDialog(
          title: const Text('Add Project Order'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                    controller: nameCtrl,
                    decoration: const InputDecoration(
                        labelText: 'Project name',
                        border: OutlineInputBorder())),
                const SizedBox(height: 12),
                TextField(
                    controller: customerCtrl,
                    decoration: const InputDecoration(
                        labelText: 'Customer name',
                        border: OutlineInputBorder())),
                const SizedBox(height: 12),
                TextField(
                    controller: priceCtrl,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(
                        labelText: 'Full price (BDT)',
                        border: OutlineInputBorder())),
                const SizedBox(height: 12),
                TextField(
                    controller: advanceCtrl,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(
                        labelText: 'Advance received (BDT)',
                        border: OutlineInputBorder())),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                        child: Text('Delivery: ${dateStr(delivery)}')),
                    TextButton(
                      onPressed: () async {
                        final picked = await showDatePicker(
                          context: ctx,
                          initialDate: delivery,
                          firstDate: DateTime(2020),
                          lastDate: DateTime(2100),
                        );
                        if (picked != null) {
                          setLocal(() => delivery = picked);
                        }
                      },
                      child: const Text('Pick date'),
                    ),
                  ],
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text('Cancel')),
            FilledButton(
                onPressed: () => Navigator.pop(ctx, true),
                child: const Text('Save')),
          ],
        ),
      ),
    );

    if (ok != true) return;
    if (nameCtrl.text.trim().isEmpty) return;
    _projects.add(Project(
      id: DateTime.now().microsecondsSinceEpoch.toString(),
      name: nameCtrl.text.trim(),
      customer: customerCtrl.text.trim(),
      price: double.tryParse(priceCtrl.text.trim()) ?? 0,
      advance: double.tryParse(advanceCtrl.text.trim()) ?? 0,
      deliveryDate: delivery,
    ));
    await _saveProjects();
  }

  Future<void> _openProject(Project p) async {
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => ProjectPage(
          project: p,
          onChanged: _saveProjects,
          onDelete: () async {
            _projects.remove(p);
            await _saveProjects();
          },
        ),
      ),
    );
    if (mounted) setState(() {});
  }

  Future<bool> _confirm(String msg) async {
    final r = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(msg),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Na')),
          FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Ha')),
        ],
      ),
    );
    return r ?? false;
  }
}

// ---------------------------- Project details ------------------------------

class ProjectPage extends StatefulWidget {
  final Project project;
  final Future<void> Function() onChanged;
  final Future<void> Function() onDelete;

  const ProjectPage({
    super.key,
    required this.project,
    required this.onChanged,
    required this.onDelete,
  });

  @override
  State<ProjectPage> createState() => _ProjectPageState();
}

class _ProjectPageState extends State<ProjectPage> {
  Project get p => widget.project;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(p.name),
        actions: [
          IconButton(
            icon: const Icon(Icons.delete),
            onPressed: () async {
              final ok = await showDialog<bool>(
                context: context,
                builder: (ctx) => AlertDialog(
                  title: const Text('Delete this project?'),
                  actions: [
                    TextButton(
                        onPressed: () => Navigator.pop(ctx, false),
                        child: const Text('Na')),
                    FilledButton(
                        onPressed: () => Navigator.pop(ctx, true),
                        child: const Text('Ha, delete')),
                  ],
                ),
              );
              if (ok == true && context.mounted) {
                await widget.onDelete();
                if (context.mounted) Navigator.pop(context);
              }
            },
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Customer: ${p.customer}'),
                  Text('Delivery date: ${dateStr(p.deliveryDate)}'
                      '${p.delivered ? '' : ' (${p.daysLeft} days left)'}'),
                  const Divider(),
                  _row('Full price', taka(p.price)),
                  _row('Advance', taka(p.advance)),
                  _row('Due (to receive)', taka(p.due), bold: true),
                  _row('Total cost', taka(p.totalCost)),
                  _row('Profit', taka(p.profit),
                      bold: true,
                      color: p.profit >= 0 ? Colors.green : Colors.red),
                  const SizedBox(height: 8),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Delivered'),
                    value: p.delivered,
                    onChanged: (v) async {
                      setState(() => p.delivered = v);
                      await widget.onChanged();
                    },
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),
          const Text('Equipment / Expenses',
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
          const SizedBox(height: 8),
          if (p.expenses.isEmpty)
            const Card(
              child: Padding(
                padding: EdgeInsets.all(16),
                child: Text('No expenses added yet.'),
              ),
            )
          else
            ...p.expenses.map((e) => Card(
                  child: ListTile(
                    title: Text(e.item),
                    trailing: Text(taka(e.price),
                        style: const TextStyle(fontWeight: FontWeight.bold)),
                    onLongPress: () async {
                      setState(() => p.expenses.remove(e));
                      await widget.onChanged();
                    },
                  ),
                )),
          const Padding(
            padding: EdgeInsets.only(top: 8),
            child: Text('Long-press an item to delete it.',
                style: TextStyle(color: Colors.grey, fontSize: 12)),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _addExpense,
        icon: const Icon(Icons.add),
        label: const Text('Add Expense'),
      ),
    );
  }

  Widget _row(String label, String value,
      {bool bold = false, Color? color}) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(label),
          Text(value,
              style: TextStyle(
                  fontWeight: bold ? FontWeight.bold : null, color: color)),
        ],
      ),
    );
  }

  Future<void> _addExpense() async {
    final itemCtrl = TextEditingController();
    final priceCtrl = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Equipment / Expenses Add'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
                controller: itemCtrl,
                decoration: const InputDecoration(
                    labelText: 'Item (ESP32, servo...)',
                    border: OutlineInputBorder())),
            const SizedBox(height: 12),
            TextField(
                controller: priceCtrl,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                    labelText: 'Price (BDT)', border: OutlineInputBorder())),
          ],
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancel')),
          FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Save')),
        ],
      ),
    );
    if (ok != true) return;
    final price = double.tryParse(priceCtrl.text.trim()) ?? 0;
    if (itemCtrl.text.trim().isEmpty || price <= 0) return;
    setState(() {
      p.expenses.add(ProjectExpense(
        id: DateTime.now().microsecondsSinceEpoch.toString(),
        item: itemCtrl.text.trim(),
        price: price,
      ));
    });
    await widget.onChanged();
  }
}
