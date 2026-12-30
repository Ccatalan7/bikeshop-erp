import 'package:flutter/material.dart';

import '../../../shared/widgets/person_face.dart';
import '../services/team_people.dart';

/// La cara de alguien del equipo: su foto, o su inicial con un color que es
/// siempre el mismo. El punto dice que está en el taller; al lado va escrito.
class TeamFace extends StatelessWidget {
  const TeamFace({super.key, required this.person, this.size = 40});

  final TeamPerson person;
  final double size;

  @override
  Widget build(BuildContext context) => PersonFace(
        id: person.userId,
        name: person.name,
        photo: person.photo,
        here: person.here,
        size: size,
      );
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
