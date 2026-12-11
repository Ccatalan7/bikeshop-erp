part of '../website_editor_panel.dart';

/// The inspector of the heading a page draws around its blocks: its words
/// are the page's, how it looks is the same on every page of its kind.
class _PageHeadingControls extends StatelessWidget {
  const _PageHeadingControls({
    super.key,
    required this.heading,
    this.showHeader = true,
  });

  final WebsitePageHeadingEditing heading;
  final bool showHeader;

  @override
  Widget build(BuildContext context) {
    final title = heading.wordsOf(WebsitePartText.pageTitle);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (showHeader)
          _PanelCrumbs(
            parent: heading.page.title,
            title: heading.label,
            backKey: const ValueKey('page-heading-back'),
            onBack: () => heading.provider.selectBlock(null),
          ),
        Expanded(
          child: ListView(
            key: PageStorageKey<String>(
              'website_page_heading_${heading.selectionId}',
            ),
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 28),
            children: [
              _PanelGroup(
                title: 'Textos',
                children: [
                  _PartTextField(
                    texts: heading,
                    text: WebsitePartText.pageTitle,
                    field: _EditorTextField(
                      key: const ValueKey('page-heading-title'),
                      label: 'Título',
                      value: title,
                      onChanged: (words) => heading.write(
                        WebsitePartText.pageTitle,
                        words: words,
                      ),
                    ),
                  ),
                  _PartTextField(
                    texts: heading,
                    text: WebsitePartText.pageLead,
                    field: _EditorTextField(
                      key: const ValueKey('page-heading-lead'),
                      label: 'Texto · también en Google',
                      value: heading.wordsOf(WebsitePartText.pageLead),
                      maxLines: 4,
                      onChanged: (words) => heading.write(
                        WebsitePartText.pageLead,
                        words: words,
                      ),
                    ),
                  ),
                ],
              ),
              _PanelGroup(
                title: 'Medidas',
                last: true,
                children: [_PartMeasures(part: heading)],
              ),
            ],
          ),
        ),
      ],
    );
  }
}
