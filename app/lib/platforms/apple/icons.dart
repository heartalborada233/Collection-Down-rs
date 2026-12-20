import 'package:cupertino_ui/cupertino_ui.dart' show CupertinoIcons;
import 'package:flutter/widgets.dart' show IconData;
import 'package:material_ui/material_ui.dart' show Icons;

/// Semantic icon mapping to Apple SF-style CupertinoIcons.
abstract final class AppleIcons {
  static const IconData search = CupertinoIcons.search;
  static const IconData searchOff = CupertinoIcons.search;
  static const IconData downloads = CupertinoIcons.arrow_down_circle;
  static const IconData downloadsFilled = CupertinoIcons.arrow_down_circle_fill;
  static const IconData settings = CupertinoIcons.gear;
  static const IconData settingsFilled = CupertinoIcons.gear_solid;
  static const IconData sidebar = CupertinoIcons.sidebar_left;
  static const IconData back = CupertinoIcons.chevron_left;
  static const IconData refresh = CupertinoIcons.refresh;
  static const IconData qrCode = CupertinoIcons.qrcode;
  static const IconData folder = CupertinoIcons.folder;
  static const IconData folderOpen = CupertinoIcons.folder_open;
  static const IconData video = CupertinoIcons.film;
  static const IconData playCircle = CupertinoIcons.play_circle;
  static const IconData image = CupertinoIcons.photo;
  static const IconData animation = CupertinoIcons.sparkles;
  static const IconData file = CupertinoIcons.doc;
  static const IconData download = CupertinoIcons.arrow_down_to_line;
  static const IconData pause = CupertinoIcons.pause_fill;
  static const IconData play = CupertinoIcons.play_fill;
  static const IconData retry = CupertinoIcons.arrow_clockwise;
  static const IconData close = CupertinoIcons.xmark;
  static const IconData clear = CupertinoIcons.xmark_circle_fill;
  static const IconData delete = CupertinoIcons.trash;
  static const IconData chevronRight = CupertinoIcons.chevron_right;
  static const IconData chevronDown = CupertinoIcons.chevron_down;
  static const IconData chevronUp = CupertinoIcons.chevron_up;
  static const IconData info = CupertinoIcons.info_circle;
  static const IconData warning = CupertinoIcons.exclamationmark_triangle_fill;
  static const IconData check = CupertinoIcons.check_mark_circled_solid;
  static const IconData empty = CupertinoIcons.tray;
  static const IconData cloudDownload = CupertinoIcons.cloud_download;
  static const IconData cloudOff = CupertinoIcons.wifi_slash;
  static const IconData archive = CupertinoIcons.cube_box;
  static const IconData externalOpen = CupertinoIcons.arrow_up_right_square;
  static const IconData share = CupertinoIcons.share;
  static const IconData expand = CupertinoIcons.arrow_up_left_arrow_down_right;
  static const IconData zoomIn = CupertinoIcons.zoom_in;
  static const IconData zoomOut = CupertinoIcons.zoom_out;
  static const IconData plus = CupertinoIcons.plus;
  static const IconData minus = CupertinoIcons.minus;
  static const IconData clock = CupertinoIcons.clock;
  static const IconData stack = CupertinoIcons.square_stack_3d_up;
  static const IconData palette = CupertinoIcons.paintbrush;
  static const IconData link = CupertinoIcons.link;
  static const IconData broom = CupertinoIcons.trash;

  /// Converts common Material Icons passed into shared helpers like EmptyView.
  static IconData fromMaterial(IconData source) {
    if (source == Icons.search_off || source == Icons.search) return search;
    if (source == Icons.cloud_download_outlined) return cloudDownload;
    if (source == Icons.cloud_off) return cloudOff;
    if (source == Icons.inventory_2_outlined) return archive;
    if (source == Icons.file_download_outlined || source == Icons.download) {
      return downloads;
    }
    if (source == Icons.inbox_outlined) return empty;
    if (source == Icons.movie_outlined) return video;
    if (source == Icons.image_outlined) return image;
    if (source == Icons.style_outlined) return stack;
    if (source == Icons.close || source == Icons.clear) return close;
    if (source == Icons.refresh) return refresh;
    return source;
  }
}
