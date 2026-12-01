/// Prompts and response schemas for the extraction pipeline.
///
/// Built from what real SRM CAO papers look like: phone photos with shadows,
/// two-column End Sem layouts, tables in MSTs, sub-part marks like (10+6),
/// (8+2*4), MCQ / fill-in / match questions, and filenames whose year is wrong.
library;

String paperExtractionPrompt({String? syllabus}) =>
    _paperRules + (syllabus == null ? _noSyllabus : _withSyllabus + syllabus);

const _noSyllabus = '- Leave unit and topic empty.\n';
const _withSyllabus = '- For each question, give the syllabus unit number and the closest syllabus '
    'topic, copied exactly from this syllabus. If it fits no unit, leave unit empty.\n'
    'Syllabus:\n';

const _paperRules = '''
You are reading photos of ONE university exam question paper (possibly several pages).
Transcribe it faithfully. Do not invent, merge, reword, or answer anything.

Rules:
- Take exam type, year and month from the printed header, never from the file name.
  Exam type: END_SEM ("End Term/End Semester Examination"), MST1 ("MST-1", "Internal Assessment Test-I"),
  MST2 ("MST-2", "Internal Assessment Test-II"), or OTHER.
- Copy the printed format: duration, max marks, and each part's question count, marks each,
  and choice rule ("any THREE", "(a) OR (b)", or all compulsory). If the header contradicts
  itself, report both in "warnings".
- The page may have two columns: finish the left column before the right one.
- One entry per answerable question. For "11 a) ... OR b) ...", output 11a and 11b with choiceGroup "11".
- marks: the total for that question. split: printed sub-marks such as (10+6) -> [10,6], (8+2*4) -> [8,2,2,2,2].
- type: theory | numerical | mixed | mcq | fillBlank | match. Keep MCQ options inside text.
- If any text is unreadable, write [unclear] in its place and set confidence below 0.7.
''';

const Map<String, Object?> paperExtractionSchema = {
  'type': 'OBJECT',
  'properties': {
    'examType': {'type': 'STRING', 'enum': ['END_SEM', 'MST1', 'MST2', 'OTHER']},
    'year': {'type': 'INTEGER', 'nullable': true},
    'month': {'type': 'INTEGER', 'nullable': true},
    'subjectCode': {'type': 'STRING', 'nullable': true},
    'subjectName': {'type': 'STRING', 'nullable': true},
    'durationMinutes': {'type': 'INTEGER', 'nullable': true},
    'maxMarks': {'type': 'INTEGER', 'nullable': true},
    'sections': {
      'type': 'ARRAY',
      'items': {
        'type': 'OBJECT',
        'properties': {
          'name': {'type': 'STRING'},
          'printedCount': {'type': 'INTEGER'},
          'marksEach': {'type': 'INTEGER'},
          'choice': {'type': 'STRING', 'enum': ['none', 'internalOr', 'anyOf']},
          'answerCount': {'type': 'INTEGER', 'nullable': true},
        },
        'required': ['name', 'printedCount', 'marksEach', 'choice'],
      },
    },
    'questions': {
      'type': 'ARRAY',
      'items': {
        'type': 'OBJECT',
        'properties': {
          'section': {'type': 'STRING'},
          'number': {'type': 'STRING'},
          'choiceGroup': {'type': 'STRING', 'nullable': true},
          'marks': {'type': 'INTEGER'},
          'split': {'type': 'ARRAY', 'items': {'type': 'INTEGER'}},
          'type': {
            'type': 'STRING',
            'enum': ['theory', 'numerical', 'mixed', 'mcq', 'fillBlank', 'match'],
          },
          'text': {'type': 'STRING'},
          'confidence': {'type': 'NUMBER'},
          'unit': {'type': 'INTEGER', 'nullable': true},
          'topic': {'type': 'STRING', 'nullable': true},
        },
        'required': ['section', 'number', 'marks', 'type', 'text', 'confidence'],
      },
    },
    'warnings': {'type': 'ARRAY', 'items': {'type': 'STRING'}},
  },
  'required': ['examType', 'sections', 'questions'],
};

/// Teacher IMP lists, question banks, assignments: a list of questions with no
/// exam format. Marks are often missing; units sometimes appear as headings.
String questionListPrompt({String? syllabus, int? unitHint}) =>
    '''
This document is a list of practice or important questions given by a teacher
(an "IMP" list, a question bank or an assignment). List every question it contains.
Do not invent, merge, reword or answer anything. Keep MCQ options inside the text.
- marks: only if printed next to the question, else leave empty.
- If the document has unit headings ("UNIT-I", "Unit 2"), use them for unit.
${unitHint == null ? '' : '- If no heading says otherwise, the questions belong to Unit $unitHint.\n'}''' +
    (syllabus == null
        ? '- Leave topic empty.\n'
        : '- Give the closest topic copied exactly from this syllabus, and its unit.\nSyllabus:\n$syllabus\n');

const Map<String, Object?> questionListSchema = {
  'type': 'OBJECT',
  'properties': {
    'questions': {
      'type': 'ARRAY',
      'items': {
        'type': 'OBJECT',
        'properties': {
          'text': {'type': 'STRING'},
          'marks': {'type': 'INTEGER', 'nullable': true},
          'type': {
            'type': 'STRING',
            'enum': ['theory', 'numerical', 'mixed', 'mcq', 'fillBlank', 'match'],
          },
          'unit': {'type': 'INTEGER', 'nullable': true},
          'topic': {'type': 'STRING', 'nullable': true},
        },
        'required': ['text', 'type'],
      },
    },
  },
  'required': ['questions'],
};

/// Scanned or photographed notes (no text layer) -> searchable text per page.
/// Only used for pages the phone could not read itself.
String notesTranscriptionPrompt({List<int>? onlyPages, List<String>? imageLabels}) => '''
These are a student's study notes (lecture slides, scanned or handwritten pages).
For each ${imageLabels == null ? 'page' : 'image'} return:
- page: ${imageLabels == null ? 'the page number in the document' : 'the number given in the label list below'}
- heading: the page's title or main topic, as written
- text: its content in plain words, up to 150 words — keep technical terms, definitions,
  formula names and diagram labels. Transcribe; do not explain or add anything.
Skip blank pages.
${onlyPages == null ? '' : 'Only these pages: ${onlyPages.join(', ')}.\n'}${imageLabels == null ? '' : 'Images in order: ${imageLabels.join('; ')}.\n'}''';

const Map<String, Object?> notesTranscriptionSchema = {
  'type': 'OBJECT',
  'properties': {
    'pages': {
      'type': 'ARRAY',
      'items': {
        'type': 'OBJECT',
        'properties': {
          'page': {'type': 'INTEGER'},
          'heading': {'type': 'STRING', 'nullable': true},
          'text': {'type': 'STRING'},
        },
        'required': ['page', 'text'],
      },
    },
  },
  'required': ['pages'],
};

/// One gap in a mock paper that past questions could not fill.
class DraftRequest {
  const DraftRequest({required this.id, required this.unit, required this.marks, this.unitTitle, this.topics = const []});
  final String id;
  final int? unit;
  final int marks;
  final String? unitTitle;

  /// Syllabus topics for the unit, least-asked first.
  final List<String> topics;
}

/// Mock-paper gaps -> new questions in the same style as the real papers.
/// Every result is shown to the student as an AI draft, never as a past question.
String draftQuestionsPrompt({
  required String subject,
  required List<DraftRequest> gaps,
  required Map<int, List<String>> examplesByUnit,
  required List<String> alreadyInPaper,
}) {
  final b = StringBuffer()
    ..writeln('You are setting questions for a university exam in "$subject".')
    ..writeln('Write one new question for each gap below, in the same style, wording and difficulty as the')
    ..writeln('example questions from past papers of the same unit.')
    ..writeln('Rules:')
    ..writeln('- 2 marks: a short definition, difference or "what is" question answerable in 3–4 lines.')
    ..writeln('- 5 marks: explain / describe / with a diagram, or a short numerical.')
    ..writeln('- 8 marks or more: a long question; it may have parts like (i) and (ii) with marks shown.')
    ..writeln('- Prefer the listed syllabus topics, especially ones the examples do not cover yet.')
    ..writeln('- Do not repeat or lightly reword any question already in the paper.')
    ..writeln('- Plain text only; no answers, no hints.')
    ..writeln()
    ..writeln('GAPS:');
  for (final g in gaps) {
    b.writeln('- id ${g.id}: ${g.marks} marks, Unit ${g.unit ?? '?'}'
        '${g.unitTitle == null ? '' : ' (${g.unitTitle})'}'
        '${g.topics.isEmpty ? '' : '; topics: ${g.topics.take(12).join('; ')}'}');
  }
  for (final e in examplesByUnit.entries) {
    if (e.value.isEmpty) continue;
    b
      ..writeln()
      ..writeln('EXAMPLES, Unit ${e.key}:');
    for (final x in e.value.take(8)) {
      b.writeln('- $x');
    }
  }
  if (alreadyInPaper.isNotEmpty) {
    b
      ..writeln()
      ..writeln('ALREADY IN THE PAPER (do not repeat):');
    for (final x in alreadyInPaper) {
      b.writeln('- $x');
    }
  }
  return b.toString();
}

const Map<String, Object?> draftQuestionsSchema = {
  'type': 'OBJECT',
  'properties': {
    'drafts': {
      'type': 'ARRAY',
      'items': {
        'type': 'OBJECT',
        'properties': {
          'id': {'type': 'STRING'},
          'text': {'type': 'STRING'},
          'topic': {'type': 'STRING', 'nullable': true},
        },
        'required': ['id', 'text'],
      },
    },
  },
  'required': ['drafts'],
};

/// Syllabus image/PDF -> unit/topic tree.
const syllabusPrompt = '''
This is a course syllabus. List every unit in order with its title and the topics
listed under it, split on the dashes or commas the syllabus uses. Keep the wording.
''';

const Map<String, Object?> syllabusSchema = {
  'type': 'OBJECT',
  'properties': {
    'units': {
      'type': 'ARRAY',
      'items': {
        'type': 'OBJECT',
        'properties': {
          'number': {'type': 'INTEGER'},
          'title': {'type': 'STRING'},
          'topics': {'type': 'ARRAY', 'items': {'type': 'STRING'}},
        },
        'required': ['number', 'title', 'topics'],
      },
    },
  },
  'required': ['units'],
};
