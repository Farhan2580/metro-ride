// Sizes of the line, its stations and its trains, in metres. Heights are
// above the street. Our own drawing of an elevated metro, scaled to Line 6:
// six-car trains of 19.5 m cars, 180 m stations, overhead wire at 1500 V.

export const H = {
  girderBottom: 9.2,
  deckTop: 11.4,
  slabTop: 11.6,
  railTop: 11.77,
  platformTop: 12.85,
  contact: 16.57, // the wire the pantograph touches
  messenger: 17.75, // the wire that holds it up, at a mast
  lane: 2.1, // track centre from the middle of the deck
};

export const CAR = {
  L: 19.5,
  pitch: 20.3, // centre to centre of coupled cars
  bogie: 6.9, // bogie centre from car centre
};

/** Door centres along a car, nose of a cab car at +x. */
export const DOORS_MID = [-7.2, -2.4, 2.4, 7.2];
export const DOORS_CAB = [-7.2, -2.4, 2.4, 6.2];

/** Door centres along a whole train from its middle, toward its front. The
 * train is the same both ways round, so platforms fit either direction. */
export function trainDoorOffsets() {
  const out = [];
  for (let c = 0; c < 6; c++) {
    const centre = (2.5 - c) * CAR.pitch;
    const local = c === 0 ? DOORS_CAB : c === 5 ? DOORS_CAB.map((x) => -x) : DOORS_MID;
    for (const x of local) out.push(centre + x);
  }
  return out.sort((a, b) => a - b);
}

export const STATION_HALF = 90; // half a station's length
export const PLATFORM_HALF = 76;
export const CHUNK = 1000; // the line is drawn in pieces this long, so off-screen pieces are skipped
