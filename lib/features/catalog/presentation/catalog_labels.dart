import 'package:flutter/widgets.dart';
import 'package:gettext_i18n/gettext_i18n.dart';
import 'package:quickgui/features/catalog/domain/catalog_metadata.dart';

part 'catalog_labels_a_f.dart';
part 'catalog_labels_g_l.dart';
part 'catalog_labels_humanize.dart';
part 'catalog_labels_m_r.dart';
part 'catalog_labels_s_z.dart';

String catalogCategoryLabel(
  BuildContext context,
  CatalogTagCategory category,
) => switch (category) {
  CatalogTagCategory.family => context.t('Family'),
  CatalogTagCategory.base => context.t('Base system'),
  CatalogTagCategory.purpose => context.t('Purpose'),
  CatalogTagCategory.desktop => context.t('Desktop environment'),
  CatalogTagCategory.architecture => context.t('Architecture'),
  CatalogTagCategory.platform => context.t('Target platform'),
  CatalogTagCategory.installation => context.t('Installation and image'),
  CatalogTagCategory.releaseModel => context.t('Release model'),
  CatalogTagCategory.technology => context.t('Technology'),
  CatalogTagCategory.licensing => context.t('Licensing'),
  CatalogTagCategory.audience => context.t('Experience level'),
  CatalogTagCategory.resources => context.t('Resource requirements'),
  CatalogTagCategory.language => context.t('Language'),
  CatalogTagCategory.projectStatus => context.t('Project status'),
  CatalogTagCategory.downloadStatus => context.t('Download status'),
  CatalogTagCategory.compatibility => context.t('Quickemu compatibility'),
  CatalogTagCategory.editorial => context.t('Editorial'),
};

String catalogTagLabel(BuildContext context, String id) =>
    _catalogTagLabelAf(context, id) ??
    _catalogTagLabelGl(context, id) ??
    _catalogTagLabelMr(context, id) ??
    _catalogTagLabelSz(context, id) ??
    _humanizeTagId(id);
