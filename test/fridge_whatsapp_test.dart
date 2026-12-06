import 'package:flutter_test/flutter_test.dart';
import 'package:pro_avif/models/stock.dart';

Fridge _f(String name, double t, double h) => Fridge(
  location: StockLocation(id: name, name: name, type: 'frigo', readingHour: '22:00'),
  day: FridgeReading(
    id: 'r$name', locationId: name, date: '2026-12-05', hour: '22:00',
    temperature: t, humidity: h, status: 'ok', tempMin: 2, tempMax: 8,
  ),
);

void main() {
  test('relevé WhatsApp au format de la fiche du client', () {
    expect(
      fridgeWhatsAppText([_f('EXT1', 6.3, 70.8), _f('EXT 2', 1.2, 70.8)]),
      '.#FRIGOS POUR VACCINS\nHoraire relevé: 22h\n\n* EXT1\nTemp: 6.3°C\nHumidité: 70.8%\n\n'
      '* EXT 2\nTemp: 1.2°C\nHumidité: 70.8%',
    );
  });

  test('un frigo non relevé n\'apparaît pas', () {
    final empty = Fridge(location: StockLocation(id: 'x', name: 'EXT3', type: 'frigo'));
    expect(fridgeWhatsAppText([_f('EXT1', 6.3, 70.8), empty]).contains('EXT3'), isFalse);
  });
}
