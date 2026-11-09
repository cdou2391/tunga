import 'package:flutter/material.dart';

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
        title: Text(
          'Notifications',
          style: text.titleLarge?.copyWith(fontWeight: FontWeight.w700),
        ),
      ),
      body: SafeArea(
        child: ListenableBuilder(
          listenable: notices,
          builder: (context, _) {
            final items = notices.all();
            if (items.isEmpty) {
              return Center(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.all(RangaSpacing.screen),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.notifications_none,
                        size: 48,
                        color: RangaColors.primary,
                      ),
                      const SizedBox(height: RangaSpacing.screen),
                      Text(
                        'No service notices yet',
                        style: text.titleLarge,
                        textAlign: TextAlign.center,
                      ),
                      const SizedBox(height: RangaSpacing.base),
                      Text(
                        'MoMo service messages will appear here when notification access is enabled.',
                        textAlign: TextAlign.center,
                        style: text.bodyMedium?.copyWith(
                          color: RangaColors.secondaryText,
                        ),
                      ),
                    ],
                  ),
                ),
              );
            }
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
