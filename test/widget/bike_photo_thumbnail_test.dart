import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vinabike_erp/modules/bikeshop/models/bikeshop_models.dart';
import 'package:vinabike_erp/modules/bikeshop/widgets/bike_photo_thumbnail.dart';
import 'package:vinabike_erp/modules/bikeshop/widgets/workshop_mobile_bike_chooser.dart';

Bike _bike(String id, {String? cover, List<String> photos = const []}) => Bike(
      id: id,
      tenantId: 'taller',
      customerId: 'cliente',
      brand: 'Polygon',
      model: id,
      imageUrl: cover,
      imageUrls: photos,
    );

/// La foto de la bici en la lista de trabajos del teléfono: el ingreso por fotos
/// la dejaba en la ficha y la tarjeta seguía mostrando un ícono (2026-12-28).
void main() {
  test('un trabajo muestra la foto de su primera bici que tenga una', () {
    expect(BikePhotoThumbnail.urlOf([_bike('a'), _bike('b')]), isNull);
    expect(
        BikePhotoThumbnail.urlOf([
          _bike('a', cover: '  '),
          _bike('b', photos: ['https://fotos.invalid/b.jpg']),
          _bike('c', cover: 'https://fotos.invalid/c.jpg'),
        ]),
        'https://fotos.invalid/b.jpg');
  });

  testWidgets('ocupa siempre lo mismo, también si la foto no llega',
      (tester) async {
    await tester.pumpWidget(const MaterialApp(
      home: Center(
        child: BikePhotoThumbnail(url: 'https://fotos.invalid/b.jpg'),
      ),
    ));
    final size = tester.getSize(find.byType(BikePhotoThumbnail));
    expect(size, const Size(84, 56));
    expect(find.byIcon(Icons.pedal_bike_outlined), findsOneWidget);
    await tester.pump(const Duration(seconds: 1));
    expect(tester.getSize(find.byType(BikePhotoThumbnail)), size);
    expect(tester.takeException(), isNull);
  });

  testWidgets('para elegir entre dos bicis se ve la de cada una',
      (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: WorkshopMobileBikeChooser(
          jobLabel: 'PG-1',
          linkedBikeCount: 2,
          bikes: [
            _bike('Siskiu', cover: 'https://fotos.invalid/s.jpg'),
            _bike('Path'),
          ],
          onSelected: (_) {},
          onClose: () {},
        ),
      ),
    ));
    expect(find.byType(BikePhotoThumbnail), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
