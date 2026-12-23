import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';

import '../api/member_pictures.dart';
import '../api/models.dart';
import '../main.dart';
import '../theme.dart';
import 'ride_art.dart';

/// Up to two initials from a rider's own name ("Rohan M." → "RM"), or null when they have not set one.
String? memberInitials(String? name) {
  final words = (name ?? '').trim().split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList();
  if (words.isEmpty) return null;
  final letters = [words.first, if (words.length > 1) words.last].map((w) => w.characters.first.toUpperCase());
  return letters.join();
}

/// A member's picture, or their initials on a colour disc while it loads or when they have none.
class MemberAvatar extends StatefulWidget {
  const MemberAvatar({super.key, required this.communityId, required this.member, this.radius = 22});
  final String communityId;
  final Member member;
  final double radius;

  @override
  State<MemberAvatar> createState() => _MemberAvatarState();
}

class _MemberAvatarState extends State<MemberAvatar> {
  Future<Uint8List?>? _loading;
  String? _digest;

  void _load() {
    final digest = widget.member.photoDigest;
    if (digest == _digest) return;
    _digest = digest;
    _loading = digest == null ? null : memberPicture(AuthScope.read(context).api, widget.communityId, widget.member);
  }

  @override
  Widget build(BuildContext context) {
    _load();
    final initials = memberInitials(widget.member.displayName);
    final color = AppColors.avatars[stableHash(widget.member.accountId) % AppColors.avatars.length];
    final fallback = CircleAvatar(radius: widget.radius, backgroundColor: color,
      child: initials == null
          ? Icon(Icons.person, size: widget.radius, color: Colors.white)
          : Text(initials, style: TextStyle(fontFamily: AppText.barlow, fontSize: widget.radius * 0.8, height: 1,
              fontWeight: FontWeight.w700, color: Colors.white)));
    final loading = _loading;
    if (loading == null) return ExcludeSemantics(child: fallback);
    return ExcludeSemantics(child: FutureBuilder<Uint8List?>(future: loading, builder: (context, snapshot) {
      final bytes = snapshot.data;
      if (bytes == null) return fallback;
      return CircleAvatar(radius: widget.radius, backgroundColor: context.colors.accentSoft, foregroundImage: MemoryImage(bytes),
        child: fallback.child);
    }));
  }
}

/// The Leader's small gold crown (design 09): a band with three points, drawn rather than taken from an icon font, which
/// has no crown.
class Crown extends StatelessWidget {
  const Crown({super.key, this.size = 18, this.semanticLabel});
  final double size;
  final String? semanticLabel;

  @override
  Widget build(BuildContext context) {
    final crown = CustomPaint(size: Size(size, size), painter: const _CrownPainter());
    return semanticLabel == null ? ExcludeSemantics(child: crown) : Semantics(label: semanticLabel, image: true, child: crown);
  }
}

class _CrownPainter extends CustomPainter {
  const _CrownPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, h = size.height;
    final paint = Paint()..color = AppColors.crown..isAntiAlias = true;
    // Three points over a band, in a 24-unit box like a Material icon.
    double x(double v) => v / 24 * w;
    double y(double v) => v / 24 * h;
    canvas.drawPath(Path()
      ..moveTo(x(3), y(7))
      ..lineTo(x(8), y(12))
      ..lineTo(x(12), y(5))
      ..lineTo(x(16), y(12))
      ..lineTo(x(21), y(7))
      ..lineTo(x(19.5), y(17))
      ..lineTo(x(4.5), y(17))
      ..close(), paint);
    canvas.drawRRect(RRect.fromLTRBR(x(4.5), y(18.5), x(19.5), y(20.5), Radius.circular(x(1))), paint);
  }

  @override
  bool shouldRepaint(_CrownPainter oldDelegate) => false;
}

/// One member in a list: picture, name with a crown for the Leader, and their community role.
class MemberRow extends StatelessWidget {
  const MemberRow({super.key, required this.communityId, required this.member, this.you = false, this.detail});
  final String communityId;
  final Member member;
  final bool you;

  /// Shown after the role, such as "joined 9:05 AM".
  final String? detail;

  @override
  Widget build(BuildContext context) {
    final name = you ? '${member.name} (you)' : member.name;
    final role = [member.role.label, ?detail].join(' · ');
    return Semantics(container: true, label: '$name, ${member.role.label}${detail == null ? '' : ', $detail'}', child: ExcludeSemantics(
      child: Padding(padding: const EdgeInsets.symmetric(vertical: Space.sm), child: Row(children: [
        // Leaders wear the crown on their avatar (design page 19).
        Stack(clipBehavior: Clip.none, children: [
          MemberAvatar(communityId: communityId, member: member),
          if (member.role == CommunityRole.leader) const Positioned(top: -9, right: -5, child: Crown(size: 18)),
        ]),
        const SizedBox(width: Space.md),
        Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(name, style: AppText.label.copyWith(fontSize: 14), maxLines: 1, overflow: TextOverflow.ellipsis),
          Text(role, style: context.type.muted.copyWith(fontSize: 12), maxLines: 1, overflow: TextOverflow.ellipsis),
        ])),
      ]))));
  }
}
