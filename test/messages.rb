def appended_messages(view)
  view.all_args(Scintilla::SCI_APPENDTEXT).map(&:last).join
end

assert('*Messages* is a non-file buffer and needs no focus notification') do
  app = Mrbmacs::TestSupport::Application.new
  win = app.frame.view_win
  win.calls.clear
  app.message('sent while hidden')
  assert_equal 0, win.count_of(Scintilla::SCI_APPENDTEXT)

  app.switch_to_buffer('*Messages*')
  assert_equal '', app.current_buffer.filename
  assert_nil app.current_buffer.mtime
  text = appended_messages(win)
  assert_include text, 'Logging start'
  assert_include text, 'sent while hidden'
  assert_equal [1], win.last_args(Scintilla::SCI_SETREADONLY)

  win.calls.clear
  app.call_sci_event('code' => Scintilla::SCN_FOCUSIN)
  assert_equal 0, win.count_of(Scintilla::SCI_SETTEXT)
  assert_equal 0, win.count_of(Scintilla::SCI_APPENDTEXT)
end

assert('logger writes reach the visible document once and still go to disk') do
  app = Mrbmacs::TestSupport::Application.new
  app.switch_to_buffer('*Messages*')
  app.split_window_vertically
  views = app.frame.edit_win_list.map(&:sci)
  views.each_with_index do |win, i|
    win.calls.clear
    win.test_return[Scintilla::SCI_GETMODEVENTMASK] = i + 1
    win.test_return[Scintilla::SCI_GETLENGTH] = 10
    win.test_return[Scintilla::SCI_GETCURRENTPOS] = 10
    win.test_return[Scintilla::SCI_GETANCHOR] = i == 0 ? 1 : 10
  end

  logger = app.instance_variable_get(:@logger)
  logger.error('診断エラー')
  writes = views.map { |win| win.all_args(Scintilla::SCI_APPENDTEXT) }.flatten(1)
  assert_equal 1, writes.size
  text = writes.map(&:last).join
  assert_equal [text.bytesize, text], writes.first
  assert_include text, '診断エラー'
  assert_include File.read(app.instance_variable_get(:@logfile)), text
  assert_equal 0, views.first.count_of(Scintilla::SCI_DOCUMENTEND)
  assert_equal 1, views.last.count_of(Scintilla::SCI_DOCUMENTEND)
  views.each_with_index do |win, i|
    assert_equal [[0], [i + 1]], win.all_args(Scintilla::SCI_SETMODEVENTMASK)
  end
end

assert('messages update a background pane without changing the active document') do
  app = Mrbmacs::TestSupport::Application.new
  app.switch_to_buffer('*Messages*')
  messages = app.frame.view_win
  app.split_window_vertically
  app.other_window
  app.switch_to_buffer('*scratch*')
  active = app.frame.view_win
  active.test_return[Scintilla::SCI_GETREADONLY] = 1
  active.test_return[Scintilla::SCI_GETMODIFY] = 1
  active.calls.clear
  messages.calls.clear

  app.message('background update')
  assert_equal 'background update', app.frame.echo_message
  assert_same active, app.frame.view_win
  assert_equal [], active.calls
  assert_include appended_messages(messages), 'background update'
  assert_equal [[0], [1]], messages.all_args(Scintilla::SCI_SETREADONLY)
  assert_equal 1, messages.count_of(Scintilla::SCI_SETSAVEPOINT)
end

assert('switching to a removed *Messages* buffer recreates it from memory') do
  app = Mrbmacs::TestSupport::Application.new
  previous = Mrbmacs.get_buffer_from_name(app.buffer_list, '*Messages*')
  app.close_buffer(previous)
  app.message('between buffers')
  app.frame.define_singleton_method(:select_buffer) do |default, names|
    assert_include names, '*Messages*'
    default
  end
  app.switch_to_buffer

  assert_equal '*Messages*', app.current_buffer.name
  assert_not_same previous, app.current_buffer
  assert_equal '', app.current_buffer.filename
  assert_include appended_messages(app.frame.view_win), 'between buffers'
end

assert('a new file opened from *Messages* does not receive the new file message') do
  app = Mrbmacs::TestSupport::Application.new
  app.switch_to_buffer('*Messages*')
  win = app.frame.view_win
  win.calls.clear

  app.find_file('missing-file-for-messages-test.txt')
  assert_equal 'New file', app.frame.echo_message
  assert_equal 0, win.count_of(Scintilla::SCI_SETREADONLY)
  assert_equal 0, win.count_of(Scintilla::SCI_APPENDTEXT)
  app.switch_to_buffer('*Messages*')
  assert_include appended_messages(win), 'New file'
end

assert('history drops whole records while hidden and trims visible text by byte length') do
  app = Mrbmacs::TestSupport::Application.new
  logger = app.instance_variable_get(:@logger)
  oldest = "最初\n続き\n"
  logger << oldest
  (Mrbmacs::MessageLog::MAX_ENTRIES - 1).times { logger << "x\n" }
  win = app.frame.view_win
  win.calls.clear
  app.switch_to_buffer('*Messages*')
  assert_true appended_messages(win).start_with?(oldest)

  win.calls.clear
  logger << "last\n"
  assert_equal [0, oldest.bytesize], win.last_args(Scintilla::SCI_DELETERANGE)
  assert_equal "last\n", appended_messages(win)
  assert_equal 0, win.count_of(Scintilla::SCI_CLEARALL)
end

assert('the message log still works if its diagnostic file cannot be opened') do
  log = Mrbmacs::MessageLog.new(File.join(File.dirname(__FILE__), 'test.input', 'out.log'))
  entry = "first\n"
  log.write(entry)
  entry.replace("second\n")
  log.write(entry)
  assert_include log.to_s, 'Cannot write log file'
  assert_true log.to_s.end_with?("first\nsecond\n")
end
