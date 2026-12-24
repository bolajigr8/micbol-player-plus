/// The prompt people paste into an AI chat (Gemini, ChatGPT …) with photos or screenshots of their notes, so the
/// text comes back ready for Notes to audio: clean sentences, titles, lists and pause marks (D-37).
/// Pure Dart. Edit the wording here; the guide screen shows it and copies it.
library;

const String notesAiPrompt = '''
I am sending you photos or screenshots of my reading notes. Turn them into clean text that a voice app will read aloud to me.

Please follow these rules:
1. Keep my words and meaning. Do not add your own ideas or explanations. Only fix clear spelling mistakes.
2. If a word is hard to read, write your best guess and put [?] right after it.
3. Write full sentences with normal punctuation: a full stop at the end of every sentence, and commas where a speaker would take a short breath.
4. Put an empty line between paragraphs.
5. Put each title or topic on its own line, starting with "# " (for example: # Walking by faith).
6. Write lists as lines that start with "- ".
7. Write Bible references in the normal way, like John 3:16 or Romans 8:28-30.
8. Write short forms in full, for example "Holy Spirit" instead of "H.S.", and "because" instead of "bcos".
9. Add these marks where they will help me listen. They are not read out:
   [pause] = a short stop of 1 second, before an important point
   [pause 3] = a longer stop of 3 seconds, to think about what was said
   [slow] ... [/slow] = read this part slowly (key verses, quotes, definitions)
   [repeat] ... [/repeat] = read this part twice (things I want to remember)
   [repeat 3] ... [/repeat] = read it 3 times (any number up to 5)
   --- on its own line = a new section
10. Repeat lines that matter: put [repeat] ... [/repeat] around any line I underlined, circled, starred, boxed or marked "repeat" or "x2", and around key points, confessions, prayers, declarations and memory verses I should remember. If I wrote "x3", use [repeat 3]. Keep the line itself only once inside the marks.
11. No tables, columns, emojis, page numbers or headers and footers.
12. Give me only the finished text, with nothing before or after it.
''';

/// The marks, shown in the guide (mark, what it does).
const List<(String, String)> notesMarks = [
  ('[pause]', 'A short stop (1 second)'),
  ('[pause 3]', 'A longer stop: 3 seconds (any number up to 10)'),
  ('[slow] … [/slow]', 'Read this part slowly'),
  ('[repeat] … [/repeat]', 'Read this part twice'),
  ('[repeat 3] … [/repeat]', 'Read it 3 times (any number up to 5)'),
  ('---', 'On its own line: a new section, with a longer pause'),
  ('# Title', 'A title: a pause before and after it'),
  ('- item', 'A list item: a short pause between items'),
];
