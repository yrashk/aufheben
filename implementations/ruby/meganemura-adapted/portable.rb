# frozen_string_literal: true
require_relative "lib/hegel"
require_relative "../portable"

# Route the shared program compiler through the adapted constructors.
Portable.extend(Hegel::Syntax::Methods)
