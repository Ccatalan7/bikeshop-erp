import 'package:flutter/material.dart';

import '../../../shared/themes/vinabike_theme_roles.dart';
import '../services/team_people.dart';

/// La cara de alguien del equipo: su foto, o su inicial con un color que es
/// siempre el mismo. El punto dice que está en el taller; al lado va escrito.
class TeamFace extends StatelessWidget {
  const TeamFace({super.key, required this.person, this.size = 40});

  final TeamPerson person;
  final double size;

  @override
  Widget build(BuildContext context) {
    final roles = VinabikeThemeRoles.of(context);
    final tones = [roles.info, roles.success, roles.warning, roles.neutral];
    final tone = tones[person.userId.codeUnits
            .fold(0, (sum, unit) => (sum * 31 + unit) & 0x7fffffff) %
        tones.length];
    final name = person.name.trim();
    final initial = Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(color: tone.container, shape: BoxShape.circle),
      child: Text(
        name.isEmpty ? '·' : name.substring(0, 1).toUpperCase(),
        textScaler: TextScaler.noScaling,
        style: TextStyle(
          fontSize: size * .42,
          height: 1,
          fontWeight: FontWeight.w800,
          color: tone.onContainer,
        ),
      ),
    );
    final photo = person.photo;
    return ExcludeSemantics(
      child: SizedBox.square(
        dimension: size,
        child: Stack(clipBehavior: Clip.none, children: [
          if (photo == null)
            initial
          else
            ClipOval(
              child: Image.network(
                photo,
                width: size,
                height: size,
                fit: BoxFit.cover,
                cacheWidth:
                    (size * MediaQuery.devicePixelRatioOf(context)).round(),
                errorBuilder: (_, __, ___) => initial,
              ),
            ),
          if (person.here)
            Positioned(
              right: -1,
              bottom: -1,
              child: Container(
                width: size * .32,
                height: size * .32,
                decoration: BoxDecoration(
                  color: roles.success.accent,
                  shape: BoxShape.circle,
                  border: Border.all(
                      color: Theme.of(context).colorScheme.surface, width: 2),
                ),
              ),
            ),
        ]),
      ),
    );
  }
}

/// La cara de [userId] si se sabe quién es; si no, lo de siempre.
class TeamFaceOr extends StatelessWidget {
  const TeamFaceOr({
    super.key,
    required this.userId,
    required this.otherwise,
    this.size = 40,
  });

  final String? userId;
  final Widget otherwise;
  final double size;

  @override
  Widget build(BuildContext context) => userId == null
      ? otherwise
      : ListenableBuilder(
          listenable: TeamPeople.shared,
          builder: (context, _) => switch (TeamPeople.shared.of(userId)) {
            final person? => TeamFace(person: person, size: size),
            null => otherwise,
          },
        );
}
