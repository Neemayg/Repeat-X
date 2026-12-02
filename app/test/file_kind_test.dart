import 'package:flutter_test/flutter_test.dart';
import 'package:repeatx/engine/file_kind.dart';

/// Real paths from Neemay's Semester-3 folder.
void main() {
  void expectGuess(String path, FileKind kind, {int? unit, ExamHint? exam, int? year}) {
    final g = guessFileKind(path);
    expect(g.kind, kind, reason: path);
    expect(g.unit, unit, reason: '$path unit');
    if (exam != null) expect(g.exam, exam, reason: '$path exam');
    expect(g.yearHint, year, reason: '$path year');
  }

  test('syllabus files', () {
    expectGuess('CAO/CAO_Syllabus.png', FileKind.syllabus);
    expectGuess('DBMS/DBMS_syllabus.pdf', FileKind.syllabus);
    expectGuess('Python/Python syllabus.png', FileKind.syllabus);
  });

  test('past papers, with the file-name year only as a hint', () {
    expectGuess('CAO/Paper/CAO endsem pyq 21.pdf', FileKind.paper, exam: ExamHint.endSem, year: 2021);
    expectGuess('CAO/Paper/CAO MST-1 pyq 22.pdf', FileKind.paper, exam: ExamHint.mst1, year: 2022);
    expectGuess('CAO/Paper/CAO MST-2 pyq 23.pdf', FileKind.paper, exam: ExamHint.mst2, year: 2023);
    expectGuess('CAO/Paper/cao one mst.pdf', FileKind.paper);
    expectGuess('DBMS/paper/DBMS MST-1 PYQ-24.pdf', FileKind.paper, exam: ExamHint.mst1, year: 2024);
    expectGuess('Maths-3/paper/Maths-3 endsem pyq 19.pdf', FileKind.paper, exam: ExamHint.endSem, year: 2019);
  });

  test('teacher IMP lists', () {
    expectGuess('CAO/MST-1/Unit-1/Unit 1_IMP_SIR.docx', FileKind.teacherImp, unit: 1, exam: ExamHint.mst1);
    expectGuess('CAO/IMP__questions of computer architecture.pdf', FileKind.teacherImp);
    expectGuess('CAO/MST-1/Unit-2/CAO important topics(MST_1).pdf', FileKind.teacherImp, unit: 2);
    expectGuess('Python/MST_1/python important questions.pdf', FileKind.teacherImp);
  });

  test('question banks and assignments', () {
    expectGuess('CAO/2 marker.pdf', FileKind.questionBank);
    expectGuess('DBMS/MST-1/unit-2/(AI)DBMS assignment-1.pdf', FileKind.questionBank, unit: 2);
    expectGuess('Maths-3/MST_1/Unit-1/Assignment I Fourier Series-1.pdf', FileKind.questionBank, unit: 1);
    expectGuess('DSA/MST_2/DSA-MCQ.pdf', FileKind.questionBank, exam: ExamHint.mst2);
    expectGuess('DBMS/MST-2/Unit-4/Unit-4 PYQ.pdf', FileKind.questionBank, unit: 4);
  });

  test('notes, with the unit taken from the file or its folder', () {
    expectGuess('CAO/MST-1/Unit-1/CAO_unit-1_notes_compressed (2).pdf', FileKind.notes, unit: 1);
    expectGuess('CAO/MST-1/Unit-1/UNIT-I(100_pages).pdf', FileKind.notes, unit: 1);
    expectGuess('CAO/MST-1/Unit-2/Unit-2 CAO.pptx', FileKind.notes, unit: 2);
    expectGuess('CAO/MST-2/Unit-4/CO-UNIT-IV-MemorySystem.pdf', FileKind.notes, unit: 4);
    expectGuess('DSA/MST_1/unit-2_Stack_Queue/queue_notes.pdf', FileKind.notes, unit: 2);
    expectGuess('Python/MST_2/Unit-3(FUNCTIONS + OOPS) (2).pdf', FileKind.notes, unit: 3);
    expectGuess('Maths-3/MST_2/unit-5/Unit-5_FINAL_LAkshay 2.pdf', FileKind.notes, unit: 5);
  });

  test('a file spanning two units is left for the student', () {
    final g = guessFileKind('CAO/MST-2/Unit-3,Unit-4_IMP.pdf');
    expect(g.kind, FileKind.teacherImp);
    expect(g.unit, isNull);
  });

  group('kind from content (names that give no clue)', () {
    test('syllabus', () {
      const t = 'COURSE CONTENTS\nUNIT-I\nINTRODUCTION\nOSI Reference Model, TCP/IP Model\nUNIT-II\nData Link Layer\n'
          'Framing, CRC, Hamming codes\nUNIT-III\nNetwork Layer\nIPv4, IPv6, ARP';
      expect(kindFromText(t, pages: 1), FileKind.syllabus);
    });
    test('paper with a header', () {
      const t = 'SRM UNIVERSITY\nMST-II\nDuration: 1 Hr.   Max. Marks: 20\nPART A:(5*1)\n1. Which protocol resolves an IPv4 address?';
      expect(kindFromText(t, pages: 1), FileKind.paper);
    });
    test('cropped photo of a paper: no header, but CLO codes and Bloom levels', () {
      const t = '| Explain the working of SMTP, POP, and IMAP in email CLO-5 Understand\n'
          'Compare and contrast TCP and UDP. | CLO-4\nWhat is DNS? Describe how the DNS hierarchy works.\n| Analyze';
      expect(kindFromText(t, pages: 2), FileKind.paper);
    });
    test('long unit notes', () {
      const t = 'Data Link Layer Design Issues\nThe data link layer takes packets from the network layer and encapsulates them into frames.';
      expect(kindFromText(t, pages: 61), FileKind.notes);
    });
  });
}
