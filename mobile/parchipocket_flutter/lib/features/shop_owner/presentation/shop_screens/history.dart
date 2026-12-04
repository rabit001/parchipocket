part of '../shop_screens.dart';

class BillHistoryScreen extends StatefulWidget {
  const BillHistoryScreen({super.key, required this.state});
  final AppState state;
  @override
  State<BillHistoryScreen> createState() => _BillHistoryScreenState();
}

class _BillHistoryScreenState extends State<BillHistoryScreen> {
  final TextEditingController search = TextEditingController();
  String filter = 'All';

  @override
  void initState() {
    super.initState();
    unawaited(widget.state.ensureBillsLoaded());
  }

  @override
  void dispose() {
    search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final bills =
        widget.state.shopBills.where((bill) {
          final q = search.text.toLowerCase();
          final matches =
              bill.id.toLowerCase().contains(q) ||
              bill.displayNumber.toLowerCase().contains(q) ||
              bill.customerPhone.toLowerCase().contains(q) ||
              bill.store.toLowerCase().contains(q);
          final paymentMatches =
              filter == 'All' ||
              (filter == 'Paid' && (!bill.isUdhaar || bill.isSettled)) ||
              (filter == 'Udhaar' && bill.isUdhaar && !bill.isSettled);
          return matches && paymentMatches;
        }).toList();
    return PpScaffold(
      state: widget.state,
      title: 'Bill history',
      showBack: false,
      bottomNav: true,
      bottomTab: 'billHistory',
      body: Column(
        children: <Widget>[
          TextField(
            controller: search,
            onChanged: (_) => setState(() {}),
            decoration: const InputDecoration(
              prefixIcon: Icon(Icons.search),
              hintText: 'Search receipt or customer',
            ),
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 7,
            children: <Widget>[
              for (final value in <String>['All', 'Paid', 'Udhaar'])
                ChoiceChip(
                  label: Text(value),
                  selected: filter == value,
                  onSelected: (_) => setState(() => filter = value),
                ),
            ],
          ),
          const SizedBox(height: 8),
          Expanded(
            child:
                bills.isEmpty
                    ? const PpEmptyState(
                      icon: Icons.receipt_long,
                      title: 'No bills found',
                      message: 'Create a bill or change your search.',
                    )
                    : ListView.builder(
                      itemCount: bills.length,
                      itemBuilder: (context, index) {
                        final bill = bills[index];
                        final statusLabel =
                            bill.isUdhaar
                                ? (bill.isSettled
                                    ? 'Udhaar (Settled)'
                                    : 'Udhaar (Pending)')
                                : bill.paymentMode;
                        return PpTransactionTile(
                          key: ValueKey(bill.id),
                          title: bill.displayNumber,
                          subtitle:
                              '${bill.store} · ${formatDateTime(bill.createdAt)} · $statusLabel',
                          trailing: money(bill.total),
                          icon: Icons.receipt_long_outlined,
                          onTap: () => widget.state.openBill(bill),
                        );
                      },
                    ),
          ),
          if (widget.state.hasMoreBills) ...<Widget>[
            const SizedBox(height: 8),
            Center(
              child:
                  widget.state.isLoadingMoreBills
                      ? const Padding(
                        padding: EdgeInsets.all(8),
                        child: SizedBox(
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        ),
                      )
                      : TextButton.icon(
                        onPressed: () => widget.state.loadMoreBills(),
                        icon: const Icon(Icons.expand_more, size: 18),
                        label: const Text('Load older bills'),
                      ),
            ),
          ],
        ],
      ),
    );
  }
}
