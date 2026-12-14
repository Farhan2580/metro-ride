// MRT Line-6 stations in order, north to south.
// Kamalapur is listed but marked as not yet open; set isOpen to true when it opens.

class Station {
  final String name;
  final bool isOpen;
  const Station(this.name, {this.isOpen = true});
}

const List<Station> line6Stations = [
  Station('Uttara North'),
  Station('Uttara Center'),
  Station('Uttara South'),
  Station('Pallabi'),
  Station('Mirpur 11'),
  Station('Mirpur 10'),
  Station('Kazipara'),
  Station('Shewrapara'),
  Station('Agargaon'),
  Station('Bijoy Sarani'),
  Station('Farmgate'),
  Station('Karwan Bazar'),
  Station('Shahbagh'),
  Station('Dhaka University'),
  Station('Bangladesh Secretariat'),
  Station('Motijheel'),
  Station('Kamalapur', isOpen: false),
];

List<Station> get openStations =>
    line6Stations.where((s) => s.isOpen).toList();

/// Station codes stored on the card -> station names. Codes rise from
/// Motijheel to Uttara North. Checked against real card trips; the
/// Kamalapur code is not known yet.
const Map<int, String> stationCodeNames = {
  10: 'Motijheel',
  20: 'Bangladesh Secretariat',
  25: 'Dhaka University',
  30: 'Shahbagh',
  35: 'Karwan Bazar',
  40: 'Farmgate',
  45: 'Bijoy Sarani',
  50: 'Agargaon',
  55: 'Shewrapara',
  60: 'Kazipara',
  65: 'Mirpur 10',
  70: 'Mirpur 11',
  75: 'Pallabi',
  80: 'Uttara South',
  85: 'Uttara Center',
  90: 'Uttara North',
};

String stationName(int code) => stationCodeNames[code] ?? 'Station $code';

final List<int> _codesInLineOrder = stationCodeNames.keys.toList()..sort();

/// Stations ridden between two stops, or null if either code is unknown.
int? stationsBetween(int a, int b) {
  final i = _codesInLineOrder.indexOf(a), j = _codesInLineOrder.indexOf(b);
  if (i < 0 || j < 0) return null;
  return (i - j).abs();
}
