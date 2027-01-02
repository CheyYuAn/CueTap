# Multi-segment and menu acceptance

Use tests/html-demo.json: 38, 38, and 39 actions, ending in hello, world, and cuetap. tests/single-segment-demo.json preserves the original version 1 fixture for compatibility tests.

## Menu layout

1. Open the menu with the demo off. Top to bottom: CueTap with a gear, Press to Start with the toggle shortcut, Next Segment with the advance shortcut, the name of the configuration with an arrow, Open Folder and Quit CueTap. A dashed arrow points at Press to Start. The gear leads to Arrow Hints, Launch at Login, Version and Developer.
2. Every row's text must start on the same left edge, including the two custom rows and the configuration choices below their icons. Each choice icon must be centred on its name's line, and every name must start at the same x whatever its icon. No checkmark may appear anywhere in the menu.
3. Long names must end in an ellipsis, never in a cut-off word. Every other row must read in full.

## Configuration folder and list

1. Expand Config using the native disclosure button on its right. Choices must appear inside the same menu; there must be no side submenu or separate window. Closing and reopening the menu must return to the collapsed form.
2. Choose Open Folder and copy a valid JSON there. Reopen the menu and verify it appears without load/import commands. Select it and verify the name in the menu, the checkmark in the list and the persisted selection after restart.
3. Add a malformed JSON beside valid files. It must appear disabled with a warning icon and an error tooltip. Valid files must still be selectable. Remove the malformed test file afterward.
4. While the demo is on, configuration switching is unavailable. Stop the demo and release keys, then confirm switching works again.

## Permissions

1. Switch off Input Monitoring and Accessibility for the program that launches CueTap, then run cuetap start. The icon appears, and the menu lists both, numbered.
2. Click each row, allow it, and wait two seconds. The list disappears without another command, and the shortcut works.
3. With CueTap idle, switch Accessibility off. The menu lists it again and typing works everywhere as usual. Switch it back on and confirm that CueTap recovers.

## Launch at Login

1. Click the gear, then Launch at Login, and confirm it turns On and `~/Library/LaunchAgents/com.cuetap.agent.plist` exists. No second cuetap process may start at that moment.
2. Log out and back in: exactly one CueTap must be running, from the path recorded in the property list.
3. Click it again, confirm the badge turns Off and the file is gone, and that the running process keeps working.
4. Switch it on, then edit the property list so its program path names a file that does not exist. Reopen the menu: the badge must read Off and `cuetap doctor` must report a `login_item` warning. Quit and start CueTap: the property list must be rewritten for the running executable and the badge must read On again. With a Homebrew installation the recorded path must be the `bin` link, not a versioned `Cellar` directory.

## Three positions

1. Open tests/test.html locally. Select HTML Demo, click the first field, press the toggle shortcut, and release all keys.
2. Press 38 fresh ordinary keys. Confirm the exact first text and caret. Extra keys must do nothing.
3. Plain-click the second field and type a few keys. It must remain empty. Scroll, right-click, or Command-drag without advancing.
4. Command-left-click the second field. Release mouse and Command. Type 38 times. Confirm world and no link navigation, definition jump, selection extension, or extra caret.
5. Command-left-click the third field, release, and type 39 times. Confirm cuetap. More combination clicks and typing must not restart or advance.
6. Keep typing right after the last action: nothing may reach the document. About three seconds later the demo turns itself off, the State row reads Off, and ordinary typing and the original input source return without pressing the toggle.

## Chinese input

Compile a file with a Chinese comment and a Chinese string that mixes in English and digits, and select it. Play it in VS Code and in one other application, starting once from ABC and once from Pinyin - Simplified.

1. Each switch step takes one press and the menu bar input source changes with it. Letters must appear in the composition with the candidate window open; note any application where they appear as plain Latin text instead.
2. The commit press must leave exactly the target word, with no stray letters or extra space, also for words the candidate window ranks differently. Full-width punctuation takes one press each.
3. At a switch step press the real Chinese/English key instead of an ordinary key, then type on quickly. The step must count once, and the next key must type the character after the switch. Press it at any other step: the input source must return by itself.
4. Turn the demo off in the middle of a word, and let another run finish. The original input source must return each time.
5. Compare the file with `cuetap diff`.

## Real editors and control

Repeat the three segments in three empty files, then with the second file in another editor application. Navigate with ordinary mouse clicks while waiting. Advance-click only inside the intended text area. Waiting allows application changes; switching applications while actually playing still cancels the whole demo.

Change the advance shortcut with cuetap advance set option+click while Off. Test exact matching and restart persistence, then restore cmd+click. Test toggle-off while waiting and while releasing an advance click. Re-enable and confirm segment 1 starts from zero. No stuck Command/Shift, leaked key-up, or repeated segment transition is acceptable.

With the demo Off, drag windows, select text by dragging and Command-click links in several applications for a while: all of it must behave exactly as it does without CueTap running, and `cuetap load` must still be refused while the left button is held down. Turn the demo on while holding the left button, release it, and confirm the next advance click still works.

This document is a procedure, not a claim that human editor acceptance has passed. Native automated tests consume test events before they reach user documents; they cannot prove every editor's click behavior.
