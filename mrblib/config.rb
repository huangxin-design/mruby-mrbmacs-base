module Mrbmacs
  # configuration of mrbmacs
  class Config
    attr_accessor :theme, :ext, :file_encodings, :styles

    def initialize
      @theme = Base16DefaultDarkTheme
      @styles = StyleOverrides.new
      @ext = {}
      @file_encodings = []
    end
  end
end
