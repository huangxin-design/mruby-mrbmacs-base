module Mrbmacs
  # Logger supplies formatted records after applying its severity filter.
  # Keep whole records so a multi-line exception expires as a unit.
  class MessageLog
    MAX_ENTRIES = 1000

    def initialize(logfile = nil, &on_write)
      @logfile = logfile
      @entries = []
      @on_write = on_write
    end

    def write(entry)
      write_to_file(entry) if @logfile
      # Logger#<< can receive a string that the caller reuses.
      append(entry.to_s.dup)
    end

    def close
      @file.close if @file
    end

    def to_s
      @entries.join
    end

    private

    def write_to_file(entry)
      @file ||= Logger::LogDevice.new(@logfile)
      @file.write(entry)
    rescue IOError, SystemCallError => e
      close
      @logfile = nil
      append("Cannot write log file: #{e.message}\n")
    end

    def append(entry)
      @entries << entry
      expired = @entries.shift if @entries.size > MAX_ENTRIES
      @on_write.call(entry, expired) if @on_write
    end
  end

  class Application
    def create_messages_buffer
      @current_buffer.pos = @frame.view_win.sci_get_current_pos
      create_result_buffer('*Messages*')
      @messages_buffer = @current_buffer
      @frame.view_win.sci_set_codepage(Scintilla::SC_CP_UTF8)
      @frame.view_win.sci_set_change_history(Scintilla::SC_CHANGE_HISTORY_DISABLED)
      @frame.view_win.sci_set_undo_collection(0)
      @messages_pending = true
      refresh_messages_buffer
    end

    def refresh_messages_buffer(entry = nil, expired = nil)
      return if @messages_buffer.nil? || @messages_buffer.filename != ''
      return unless entry || @messages_pending

      views = @frame.edit_win_list.select { |pane| pane.buffer.equal?(@messages_buffer) }.map(&:sci)
      if views.empty?
        @messages_pending = true
        return
      end

      # Follow the tail without moving a reader's selection in another pane.
      length = views.first.sci_get_length
      following = views.select do |view|
        @messages_pending || (view.sci_get_current_pos == length && view.sci_get_anchor == length)
      end
      update_messages_document(views, entry, expired)
      following.each(&:sci_document_end)
      views.each { |view| view.refresh if view.respond_to?(:refresh) }
    end

    private

    def update_messages_document(views, entry, expired)
      # All panes share one document. Catch up from memory on activation,
      # then append only the new record while the document stays visible.
      win = views.first
      masks = views.map(&:sci_get_mod_event_mask)
      begin
        # A synchronous modification handler can itself log a message.
        views.each { |view| view.sci_set_mod_event_mask(0) }
        win.sci_set_readonly(0)
        if @messages_pending
          win.sci_clear_all
          entry = @message_log.to_s
        elsif expired
          win.sci_delete_range(0, expired.bytesize)
        end
        win.sci_append_text(entry.bytesize, entry)
        win.sci_set_savepoint
        @messages_pending = false
      ensure
        win.sci_set_readonly(1)
        views.each_with_index { |view, i| view.sci_set_mod_event_mask(masks[i]) }
      end
    end
  end
end
