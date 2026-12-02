import 'package:flutter_test/flutter_test.dart';
import 'package:repeatx/engine/answer_linker.dart';
import 'package:repeatx/engine/notes_chunker.dart';
import 'package:repeatx/models/note_chunk.dart';
import 'package:repeatx/models/question.dart';

/// Hand-written stand-ins for note pages (the real notes stay out of this
/// public repo). Titles mirror the kind of slide headings real CAO notes use.
NoteChunk page(int n, String text, {int unit = 4}) => NoteChunk(
      id: 'c$n',
      subjectId: 's',
      fileName: 'Unit-$unit notes.pdf',
      location: 'p. $n',
      text: text,
      unit: unit,
      order: n,
    );

final notes = [
  page(7, 'Memory hierarchy\nRegisters, cache, main memory and secondary storage arranged by speed, '
      'size and cost per bit. Faster memory is smaller and more expensive.'),
  page(19, 'Internal organization of memory chips\nEach memory cell holds one bit; cells are arranged in rows '
      'and columns with word lines and bit lines, sense amplifiers and address decoders.'),
  page(33, 'Static and dynamic RAM\nSRAM keeps data while powered using flip-flops; DRAM stores charge on a '
      'capacitor and must be refreshed. RAM is volatile random access memory.'),
  page(65, 'Direct mapping\nBlock j of main memory maps onto cache block j modulo the number of cache blocks. '
      'The address splits into tag, block and word fields.'),
  page(78, 'Fully associative mapping\nAny main memory block can be placed in any cache block; the whole tag is '
      'compared associatively.'),
  page(88, 'Set-associative mapping\nCache blocks are grouped into sets; a block maps to one set and can occupy any '
      'block in it. Address fields: tag, set and word. Number of bits for each field depends on blocks per set.'),
  page(102, 'Replacement algorithms\nWhen the cache is full, LRU replaces the least recently used block; FIFO '
      'replaces the oldest; random picks any block. Page faults and hit ratio comparison.'),
  page(2, 'The arithmetic logic unit (ALU)\nPerforms arithmetic and logic operations on operands from registers.',
      unit: 2),
  page(69, 'Characteristics of pipelining\nThe pipeline overlaps stages of instruction execution: fetch, decode, '
      'execute, write back. Speedup approaches the number of stages.', unit: 2),
];

Question q(String text, {int unit = 4, String? topic}) =>
    Question(id: text, paperId: 'p', source: SourceKind.endSem, number: '1', marks: 16, text: text, unit: unit, topic: topic);

void main() {
  final linker = AnswerLinker(notes);
  String? best(Question question) => linker.linksFor(question).firstOrNull?.chunk.location;

  test('stemming joins the forms students and teachers actually use', () {
    expect(linkStem('pipelining'), linkStem('pipeline'));
    expect(linkStem('mapping'), linkStem('map'));
    expect(linkStem('memories'), linkStem('memory'));
    expect(linkStem('address'), 'address');
  });

  test('real CAO questions land on the right note page', () {
    expect(best(q('A block-set associative cache consists of 128 blocks divided into four-block sets. '
        'How many bits for TAG, SET and WORD?', topic: 'Cache memory mapping methods')), 'p. 88');
    expect(best(q('What is RAM? What is its significance?')), 'p. 33');
    expect(best(q('Draw the basic structure of memory hierarchy.')), 'p. 7');
    expect(best(q('4 page frames; reference string 4,7,6,1,7,6,1,2,7,2. Page faults with LRU and FIFO.')), 'p. 102');
    expect(best(q('What is ALU?', unit: 2)), 'p. 2');
    expect(best(q('What is pipelining?', unit: 2)), 'p. 69');
  });

  test('a question’s own unit is searched first', () {
    // "pipelining" exists only in Unit 2 notes; asked as Unit 4 it still falls back to them.
    expect(best(q('What is pipelining?', unit: 4)), 'p. 69');
    final links = linker.linksFor(q('Explain direct mapping'));
    expect(links.every((l) => l.chunk.unit == 4), isTrue);
  });

  test('no weak guesses: unrelated questions find nothing', () {
    expect(linker.linksFor(q('Explain Fourier series of a square wave')), isEmpty);
  });

  test('picture-only pages are left out of the text chunks', () {
    final chunks = chunksFromPages(
      subjectId: 's',
      fileName: 'scan.pdf',
      pageTexts: ['', 'Cache memory organisation: direct, associative and set-associative mapping functions explained', '  12  '],
    );
    expect(chunks.map((c) => c.location), ['p. 2']);
  });

  test('Word notes split at question headings', () {
    const doc = 'Unit 1\nQ1.1. Explain the evolution of computer systems from first generation to modern ones. '
        'Vacuum tubes, transistors, integrated circuits and microprocessors each defined a generation of machines, '
        'and each generation became smaller, faster, cheaper and more reliable than the one before it.\n'
        'Q1.2. Explain the functional units of a computer. Input, memory, arithmetic and logic, output and control '
        'units work together; the control unit coordinates the others through timing signals.';
    final chunks = chunksFromPlainText(subjectId: 's', fileName: 'Unit 1_IMP.docx', text: doc, unit: 1);
    expect(chunks.length, 2);
    expect(chunks[1].text, startsWith('Q1.2.'));
    expect(chunks[1].location, 'section 2');
  });
}
