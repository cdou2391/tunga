import 'package:flutter/material.dart';

import '../accounts/accounts_screen.dart' show RangaBackButton;
import '../theme/ranga_theme.dart';
import 'service_notice_book.dart';

String _receivedLabel(BuildContext context, DateTime at) {
  final local = at.toLocal();
  final formats = MaterialLocalizations.of(context);
  return '${formats.formatMediumDate(local)} · ${formats.formatTimeOfDay(TimeOfDay.fromDateTime(local), alwaysUse24HourFormat: MediaQuery.alwaysUse24HourFormatOf(context))}';
}

class ServiceNoticesScreen extends StatelessWidget {
  const ServiceNoticesScreen({super.key, required this.notices});

  final ServiceNoticeBook notices;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Scaffold(
      appBar: AppBar(
        leadingWidth: RangaSpacing.gutter - 2 + RangaSpacing.touchTarget,
        leading: const Padding(
          padding: EdgeInsets.only(left: RangaSpacing.gutter - 2),
          child: RangaBackButton(),
        ),
        titleSpacing: 12,
        title: Text('Notifications', style: RangaText.screenTitle),
      ),
      body: SafeArea(
        child: ListenableBuilder(
          listenable: notices,
          builder: (context, _) {
            final items = notices.all();
            if (items.isEmpty) return const _NoNotifications();
            return ListView(
              padding: const EdgeInsets.all(RangaSpacing.screen),
              children: [
                Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      'MoMo service notices',
                      style: text.titleMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    if (notices.unreadCount > 0)
                      TextButton(
                        onPressed: notices.markAllRead,
                        child: const Text('Mark all read'),
                      ),
                  ],
                ),
                const SizedBox(height: RangaSpacing.base),
                for (final notice in items)
                  Padding(
                    padding: const EdgeInsets.only(bottom: RangaSpacing.base),
                    child: Card(
                      clipBehavior: Clip.antiAlias,
                      child: ListTile(
                        contentPadding: const EdgeInsets.all(
                          RangaSpacing.screen,
                        ),
                        leading: Icon(
                          Icons.info_outline,
                          color: RangaColors.primary,
                        ),
                        title: Wrap(
                          spacing: RangaSpacing.base,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            Text(
                              notice.sender,
                              style: text.titleMedium?.copyWith(
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            if (!notice.isRead)
                              Text(
                                'Unread',
                                style: text.labelSmall?.copyWith(
                                  color: RangaColors.primary,
                                ),
                              ),
                          ],
                        ),
                        subtitle: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              _receivedLabel(context, notice.receivedAt),
                              style: text.bodySmall?.copyWith(
                                color: RangaColors.secondaryText,
                              ),
                            ),
                            const SizedBox(height: RangaSpacing.base),
                            Text(
                              notice.body,
                              maxLines: 3,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ],
                        ),
                        onTap: () {
                          notices.markRead(notice.id);
                          Navigator.of(context).push<void>(
                            MaterialPageRoute(
                              builder: (_) => _NoticeDetails(notice: notice),
                            ),
                          );
                        },
                      ),
                    ),
                  ),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _NoticeDetails extends StatelessWidget {
  const _NoticeDetails({required this.notice});

  final ServiceNotice notice;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Scaffold(
      appBar: AppBar(
        title: Text(
          'MoMo notice',
          style: text.titleLarge?.copyWith(fontWeight: FontWeight.w700),
        ),
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(RangaSpacing.screen),
          children: [
            Text(
              notice.sender,
              style: text.titleLarge?.copyWith(fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: RangaSpacing.base),
            Text(
              'Received ${_receivedLabel(context, notice.receivedAt)}',
              style: text.bodySmall?.copyWith(color: RangaColors.secondaryText),
            ),
            const SizedBox(height: RangaSpacing.screen),
            SelectableText(
              notice.body,
              style: text.bodyLarge?.copyWith(height: 1.5),
            ),
          ],
        ),
      ),
    );
  }
}

/// A bell in a rounded tile, inside fading rings.
class _NoNotifications extends StatelessWidget {
  const _NoNotifications();

  @override
  Widget build(BuildContext context) {
    Widget ring(double size, double opacity) => Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        border: Border.all(
          color: RangaColors.border.withValues(
            alpha: RangaColors.border.a * opacity,
          ),
        ),
      ),
    );
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(RangaSpacing.gutter),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ExcludeSemantics(
              child: SizedBox.square(
                dimension: 184,
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    ring(184, 0.6),
                    ring(132, 0.8),
                    ring(80, 1),
                    Container(
                      width: 64,
                      height: 64,
                      decoration: BoxDecoration(
                        color: RangaColors.raised,
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(color: RangaColors.border),
                      ),
                      child: Icon(
                        Icons.notifications_outlined,
                        size: 26,
                        color: RangaColors.primary,
                      ),
                    ),
                    // The small ring at the tile's corner.
                    Transform.translate(
                      offset: const Offset(31, -29),
                      child: Container(
                        width: 10,
                        height: 10,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: RangaColors.primary,
                            width: 1.5,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 32),
            Text(
              'No notifications yet',
              textAlign: TextAlign.center,
              style: RangaText.sectionTitle.copyWith(fontSize: 21),
            ),
          ],
        ),
      ),
    );
  }
}
