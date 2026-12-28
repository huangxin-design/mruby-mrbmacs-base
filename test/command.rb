assert('change mode') do
  app = Mrbmacs::TestSupport::Application.new
  test_file = "#{File.dirname(__FILE__)}/test.input"
  app.find_file(test_file)
  assert_equal 'fundamental', app.current_buffer.mode.name
  app.ruby_mode
  assert_equal 'ruby', app.current_buffer.mode.name
end

assert('respond_to_missing?') do
  app = Mrbmacs::TestSupport::Application.new

  # Test responding to existing methods
  assert_true app.respond_to?(:SCI_PRESS)
  assert_true app.respond_to?(:SCI_RELEASE)
  assert_true app.respond_to?(:sci_foobar)
  assert_true app.respond_to?(:ruby_mode)

  # Test non-existent methods
  assert_false app.respond_to?(:non_existent_method)
  assert_false app.respond_to?(:random_method)
end

assert('describe_command normalizes an omitted input schema') do
  name = :test_api_without_arguments
  Mrbmacs::Command.describe_command(
    name,
    'Test API without arguments.',
    { 'handler' => :test_api_without_arguments_handler }
  )

  api = Mrbmacs::Command.metadata[name]['api']
  assert_equal :test_api_without_arguments_handler, api['handler']
  assert_equal(
    {
      'type' => 'object',
      'properties' => {},
      'required' => [],
      'additionalProperties' => false
    },
    api['input_schema']
  )

  Mrbmacs::Command.metadata.delete(name)
end

assert('describe_command normalizes properties without changing its input') do
  name = :test_api_with_arguments
  api_definition = {
    'handler' => :test_api_with_arguments_handler,
    'input_schema' => {
      'properties' => {
        'filename' => { 'type' => 'string' },
        'line' => { 'type' => 'integer' }
      }
    }
  }
  original_definition = {
    'handler' => :test_api_with_arguments_handler,
    'input_schema' => {
      'properties' => {
        'filename' => { 'type' => 'string' },
        'line' => { 'type' => 'integer' }
      }
    }
  }

  Mrbmacs::Command.describe_command(
    name,
    'Test API with arguments.',
    api_definition
  )

  api = Mrbmacs::Command.metadata[name]['api']
  assert_equal :test_api_with_arguments_handler, api['handler']
  assert_equal(
    {
      'type' => 'object',
      'properties' => {
        'filename' => { 'type' => 'string' },
        'line' => { 'type' => 'integer' }
      },
      'required' => ['filename', 'line'],
      'additionalProperties' => false
    },
    api['input_schema']
  )
  assert_equal original_definition, api_definition

  Mrbmacs::Command.metadata.delete(name)
end

# Answers the M-x prompt with +input+ and hands the completion block to +probe+.
def stub_extended_command(app, input, &probe)
  app.frame.define_singleton_method(:echo_gets) do |_prompt, _text = '', &block|
    probe.call(block) unless probe.nil?
    input
  end
  app.frame.view_win.messages.clear
  app
end

assert('execute-extended-command runs the command that was typed') do
  app = Mrbmacs::TestSupport::Application.new
  stub_extended_command(app, 'beginning-of-buffer')

  app.execute_extended_command

  assert_equal Scintilla::SCI_DOCUMENTSTART, app.frame.view_win.messages.pop
end

assert('execute-extended-command passes arguments through to the command') do
  app = Mrbmacs::TestSupport::Application.new
  stub_extended_command(app, 'insert-file "no_such_file"')

  app.execute_extended_command

  assert_equal 'no match', app.frame.echo_message
end

assert('execute-extended-command does nothing when the prompt is cancelled') do
  app = Mrbmacs::TestSupport::Application.new
  stub_extended_command(app, nil)

  app.execute_extended_command

  assert_equal [], app.frame.view_win.messages
end

assert('execute-extended-command completes against the command list') do
  app = Mrbmacs::TestSupport::Application.new
  separator = app.frame.echo_win.sci_autoc_get_separator.chr
  candidates = nil
  length = nil
  stub_extended_command(app, nil) do |block|
    candidates, length = block.call('beginning-of-')
  end

  app.execute_extended_command

  assert_equal %w[beginning-of-buffer beginning-of-line].join(separator), candidates
  assert_equal 13, length
end

assert('execute-extended-command completes an underscore spelling too') do
  app = Mrbmacs::TestSupport::Application.new
  separator = app.frame.echo_win.sci_autoc_get_separator.chr
  candidates = nil
  stub_extended_command(app, nil) do |block|
    candidates, = block.call('beginning_of_')
  end

  app.execute_extended_command

  # Either separator matches; candidates are always offered hyphenated.
  assert_equal %w[beginning-of-buffer beginning-of-line].join(separator), candidates
end

# Starts a real command and returns the pipe the application watches. The result window shows
# buffer_name, and its text can be read from app.frame.edit_win.sci.
def start_shell_command(app, buffer_name, command)
  view = Mrbmacs::TestSupport::GuiSciView.new
  view.define_singleton_method(:sci_insert_text) { |_pos, text| @text += text }
  app.frame.edit_win.sci = view
  app.frame.edit_win.buffer = Mrbmacs::Buffer.new(buffer_name)
  watched = app.io_handler.keys
  app.exec_shell_command_popen(buffer_name, command)
  (app.io_handler.keys - watched).first
end

# One turn of the event loop of a frontend.
def handle_shell_command_output(app, io)
  IO.select([io])
  app.io_handler[io].call(app, io)
end

def finish_shell_command(app, io)
  10.times do
    break unless app.io_handler.key?(io)

    handle_shell_command_output(app, io)
  end
end

assert('exec_shell_command_popen shows the output that has arrived while the command still runs') do
  app = Mrbmacs::TestSupport::Application.new
  io = start_shell_command(app, '*result*', 'echo one; sleep 1; echo two')

  handle_shell_command_output(app, io)
  assert_equal "one\n", app.frame.edit_win.sci.text

  finish_shell_command(app, io)
  assert_equal "one\ntwo\n\necho one; sleep 1; echo two finished", app.frame.edit_win.sci.text
  assert_false app.io_handler.key?(io)
end

assert('exec_shell_command_popen keeps the output while another window is selected') do
  app = Mrbmacs::TestSupport::Application.new
  io = start_shell_command(app, '*result*', 'echo one')
  assert_not_equal '*result*', app.current_buffer.name

  finish_shell_command(app, io)

  assert_equal "one\n\necho one finished", app.frame.edit_win.sci.text
end

assert('exec_shell_command_popen stops watching the command when no window shows the result') do
  app = Mrbmacs::TestSupport::Application.new
  io = start_shell_command(app, '*result*', 'echo one')
  app.frame.edit_win.buffer = Mrbmacs::Buffer.new('other')

  finish_shell_command(app, io)

  assert_equal '', app.frame.edit_win.sci.text
  assert_false app.io_handler.key?(io)
  assert_true io.closed?
end
