// Đường dẫn ảnh/icon (thay cho flutter_gen của app cũ, cùng tên gọi: Assets.icons.icInvoice.svg()).
import 'package:flutter/widgets.dart';
import 'package:flutter_svg/flutter_svg.dart';

class $AssetsIconsGen {
  const $AssetsIconsGen();

  SvgGenImage get icChangeOrder => const SvgGenImage('assets/icons/ic_change_order.svg');
  SvgGenImage get icEdit => const SvgGenImage('assets/icons/ic_edit.svg');
  SvgGenImage get icEstimate => const SvgGenImage('assets/icons/ic_estimate.svg');
  SvgGenImage get icImage => const SvgGenImage('assets/icons/ic_image.svg');
  SvgGenImage get icInvoice => const SvgGenImage('assets/icons/ic_invoice.svg');
  SvgGenImage get icPerson => const SvgGenImage('assets/icons/ic_person.svg');
  SvgGenImage get icProposal => const SvgGenImage('assets/icons/ic_proposal.svg');
  SvgGenImage get icTrash => const SvgGenImage('assets/icons/ic_trash.svg');
  SvgGenImage get icWork => const SvgGenImage('assets/icons/ic_work.svg');
  SvgGenImage get icWorkOutline => const SvgGenImage('assets/icons/ic_work_outline.svg');

  List<SvgGenImage> get values => [
    icChangeOrder,
    icEdit,
    icEstimate,
    icImage,
    icInvoice,
    icPerson,
    icProposal,
    icTrash,
    icWork,
    icWorkOutline,
  ];
}

class Assets {
  const Assets._();
  static const $AssetsIconsGen icons = $AssetsIconsGen();
}

class SvgGenImage {
  const SvgGenImage(this.path);
  final String path;

  /// [color] tô một màu cho cả icon (giống tham số `color` cũ của flutter_svg).
  SvgPicture svg({
    Key? key,
    double? width,
    double? height,
    BoxFit fit = BoxFit.contain,
    Color? color,
    ColorFilter? colorFilter,
  }) => SvgPicture.asset(
    path,
    key: key,
    width: width,
    height: height,
    fit: fit,
    colorFilter: colorFilter ?? (color == null ? null : ColorFilter.mode(color, BlendMode.srcIn)),
  );
}
