import 'package:material_ui/material_ui.dart';

import '../../../app/theme.dart';

enum ProfileAvatar {
  panda('🐼', Color(0xffdcf6e8)),
  fox('🦊', Color(0xffffe8d2)),
  koala('🐨', Color(0xffe6eaff)),
  tiger('🐯', Color(0xfffff1bd));

  const ProfileAvatar(this.emoji, this.color);
  final String emoji;
  final Color color;
  static ProfileAvatar fromId(String id) =>
      values.where((a) => a.name == id).firstOrNull ?? panda;

  Widget picture({double radius = 26}) => CircleAvatar(
    backgroundColor: color,
    radius: radius,
    child: Text(
      emoji,
      semanticsLabel: name,
      textScaler: TextScaler.noScaling,
      style: TextStyle(fontSize: radius * 1.18, height: 1.1),
    ),
  );
}

class AvatarPicker extends StatelessWidget {
  const AvatarPicker({super.key, required this.value, required this.onChanged});
  final ProfileAvatar value;
  final ValueChanged<ProfileAvatar> onChanged;

  @override
  Widget build(BuildContext context) => Wrap(
    alignment: WrapAlignment.center,
    spacing: 8,
    runSpacing: 8,
    children: [
      for (final avatar in ProfileAvatar.values)
        Semantics(
          selected: value == avatar,
          button: true,
          child: InkWell(
            customBorder: const CircleBorder(),
            onTap: () => onChanged(avatar),
            child: Stack(
              children: [
                AnimatedContainer(
                  duration: const Duration(milliseconds: 150),
                  padding: const EdgeInsets.all(3),
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    border: Border.all(
                      width: 2,
                      color: value == avatar
                          ? KsColors.green
                          : Colors.transparent,
                    ),
                  ),
                  child: avatar.picture(radius: 25),
                ),
                if (value == avatar)
                  const Positioned(
                    right: 0,
                    bottom: 0,
                    child: CircleAvatar(
                      radius: 10,
                      backgroundColor: KsColors.green,
                      child: Icon(Icons.check, color: Colors.white, size: 14),
                    ),
                  ),
              ],
            ),
          ),
        ),
    ],
  );
}
