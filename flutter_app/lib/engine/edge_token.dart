// Port of edge-tts 7.3.1 token generation (rany2/edge-tts, LGPL-3.0).
// See assets/licenses/edge_tts.txt.
import 'dart:convert';
import 'dart:typed_data';

const initial = [
  1779033703,
  3144134277,
  1013904242,
  2773480762,
  1359893119,
  2600822924,
  528734635,
  1541459225,
];
const stateSeed = [
  4255104674,
  2435071207,
  3192492180,
  3442351626,
  1811967817,
  79508907,
  4272990180,
  66059218,
];
const scheduleSeed = [
  3945054110,
  358115615,
  2696978146,
  217723578,
  2787307148,
  3520959633,
  3235718560,
  4192668342,
  4039316851,
  1884868174,
  1904797190,
  15051571,
  3529027680,
  1920361828,
];
const constants = [
  1116352408,
  1899447441,
  3049323471,
  3921009573,
  961987163,
  1508970993,
  2453635748,
  2870763221,
  3624381080,
  310598401,
  607225278,
  1426881987,
  1925078388,
  2162078206,
  2614888103,
  3248222580,
  3835390401,
  4022224774,
  264347078,
  604807628,
  770255983,
  1249150122,
  1555081692,
  1996064986,
  2554220882,
  2821834349,
  2952996808,
  3210313671,
  3336571891,
  3584528711,
  113926993,
  338241895,
  666307205,
  773529912,
  1294757372,
  1396182291,
  1695183700,
  1986661051,
  2177026350,
  2456956037,
  2730485921,
  2820302411,
  3259730800,
  3345764771,
  3516065817,
  3600352804,
  4094571909,
  275423344,
  430227734,
  506948616,
  659060556,
  883997877,
  958139571,
  1322822218,
  1537002063,
  1747873779,
  1955562222,
  2024104815,
  2227730452,
  2361852424,
  2428436474,
  2756734187,
  3204031479,
  3329325298,
];
const coefficients = [
  [3895366065, 3005677776],
  [1155409094, 2296378653],
  [1005282748, 693190712],
  [3365689651, 3005795295],
  [2367603217, 3557143765],
  [827258325, 652566332],
  [3911487921, 1618477510],
  [4037392853, 2192753147],
  [101076211, 4199654362],
  [3665427040, 545047652],
  [3201434976, 1010595059],
  [2314848760, 3536931681],
  [905590982, 3137643201],
  [3410617286, 3311559015],
];
const mask = 0xffffffff;
int rotate(int v, int n) => ((v >> n) | (v << (32 - n))) & mask;
int sigma0(int v) => rotate(v, 7) ^ rotate(v, 18) ^ (v >> 3);
int sigma1(int v) => rotate(v, 17) ^ rotate(v, 19) ^ (v >> 10);
int rol16(int v) => rotate(v & mask, 16);
void expand(List<int> w, int from) {
  for (var i = from; i < 64; i++) {
    w.add((sigma1(w[i - 2]) + w[i - 7] + sigma0(w[i - 15]) + w[i - 16]) & mask);
  }
}

List<int> rounds(List<int> input, List<int> words, int first) {
  var a = input[0],
      b = input[1],
      c = input[2],
      d = input[3],
      e = input[4],
      f = input[5],
      g = input[6],
      h = input[7];
  for (var i = first; i < 64; i++) {
    final k = first == 14 && i == 14 ? 0xc9dc06a7 : constants[i];
    final t1 =
        h +
        (rotate(e, 6) ^ rotate(e, 11) ^ rotate(e, 25)) +
        (g ^ (e & (f ^ g))) +
        k +
        words[i];
    final t2 =
        (rotate(a, 2) ^ rotate(a, 13) ^ rotate(a, 22)) +
        ((a & b) | (c & (a | b)));
    h = g;
    g = f;
    f = e;
    e = (d + t1) & mask;
    d = c;
    c = b;
    b = a;
    a = (t1 + t2) & mask;
  }
  return [a, b, c, d, e, f, g, h];
}

List<int> tokenDigest(List<int> data) {
  final w = List<int>.filled(14, 0, growable: true)
    ..add((data[0] << 16) | (data[1] << 8) | data[2])
    ..add((data[3] << 24) | (data[4] << 16) | (data[5] << 8) | data[6]);
  for (var i = 16; i < 30; i++) {
    var value = scheduleSeed[i - 16];
    if (i - 2 >= 14) value += sigma1(w[i - 2]) ^ (i == 16 ? 0x000b92c0 : 0);
    if (i - 7 >= 14) value += w[i - 7];
    if (i - 15 >= 14) value += sigma0(w[i - 15]) ^ (i == 29 ? 0x059c0b80 : 0);
    w.add(value & mask);
  }
  w.add(
    (sigma1(w[28]) +
            w[23] +
            sigma0(w[15]) +
            w[14] +
            0xc9dc06a7 -
            constants[14]) &
        mask,
  );
  expand(w, 31);
  var working = rounds(stateSeed, w, 14);
  var state = List.generate(8, (i) => (initial[i] + working[i]) & mask);
  final length = 57 + data.length;
  final padded = <int>[
    ...data.skip(7),
    128,
    ...List.filled((55 - length) % 64, 0),
  ];
  final tail = ByteData(8)..setUint64(0, length * 8, Endian.big);
  padded.addAll(tail.buffer.asUint8List());
  for (var offset = 0; offset < padded.length; offset += 64) {
    final bytes = ByteData.sublistView(
      Uint8List.fromList(padded.sublist(offset, offset + 64)),
    );
    final words = List.generate(16, (i) => bytes.getUint32(i * 4, Endian.big));
    expand(words, 16);
    working = rounds(state, words, 0);
    state = List.generate(8, (i) => (state[i] + working[i]) & mask);
  }
  final result = ByteData(32);
  for (var i = 0; i < 8; i++) {
    result.setUint32(i * 4, state[i], Endian.big);
  }
  return result.buffer.asUint8List();
}

String edgeToken(double unixSeconds) {
  final ticks = ((unixSeconds.floor() + 11644473600) ~/ 300) * 300 * 10000000;
  final data = ascii.encode('${ticks}6A5AA1D4EAFF4E9FB37E23D68491D6F4');
  final digest = tokenDigest(data);
  final bytes = ByteData.sublistView(Uint8List.fromList(digest));
  final a = bytes.getUint32(0, Endian.little) | 1,
      b = bytes.getUint32(4, Endian.little) | 1;
  final factors = [(a * 0x82893933) & mask, (b * 0x82893933) & mask];
  final terms = List.generate(
    coefficients.length,
    (i) => (coefficients[i][0] * factors[i % 2]) & mask,
  );
  final offsets = coefficients.map((e) => e[1]).toList();
  final words = <int>[0, ...data];
  while (words.length % 8 != 0) {
    words.add(0);
  }
  final raw = ByteData.sublistView(Uint8List.fromList(words));
  for (var i = 0; i < words.length ~/ 4; i++) {
    final word = raw.getUint32(i * 4, Endian.little);
    var term = word * (i % 2 == 0 ? a : b);
    var offset = rol16(word) * (i % 2 == 0 ? 0xef0569fb : 0xc31713db);
    if (i == 0) {
      term += 0xf2f90b1a * factors[0];
      offset += 0x0b1a0000;
    }
    terms.add(term & mask);
    offsets.add(offset & mask);
  }
  var swapAcc = 0, swapLast = 0, state = 0, acc = 0;
  for (var i = 0; i < terms.length; i += 2) {
    final x = terms[i], y = terms[i + 1];
    var t = rol16((offsets[i] + x) & mask);
    var q = (t * 0x76f50f34) & mask;
    swapAcc += (rol16(q) * 0xc3efea97 + q) & mask;
    t = rol16((offsets[i + 1] + y) & mask);
    q = (t * 0x1881ce3c) & mask;
    swapLast = (rol16(q) * 0x35bd1ec9 + q) & mask;
    swapAcc = (swapAcc + swapLast) & mask;
    state = (state * a + x) & mask;
    state = (rol16(state) * 0xcf98b111) & mask;
    state = (rol16(state) * 0x87085b9f) & mask;
    state = (rol16(state) * 0x12ceb96d) & mask;
    state = (rol16(state) * 0x257e1d83) & mask;
    acc += state;
    t = (state * b + y) & mask;
    t = (rol16(t) * 0xa27416f5) & mask;
    t = (rol16(t) * 0xd38396ff) & mask;
    state = (rol16((rol16(t) * 0x7c932b89) & mask) * 0xbfa49f69) & mask;
    acc = (acc + state) & mask;
  }
  final cs = ByteData(8)
    ..setUint32(0, swapLast ^ state, Endian.little)
    ..setUint32(4, swapAcc ^ acc, Endian.little);
  String hex(List<int> value) => value
      .map((b) => b.toRadixString(16).padLeft(2, '0'))
      .join()
      .toUpperCase();
  return '${hex(cs.buffer.asUint8List())}-${hex(digest)}';
}
