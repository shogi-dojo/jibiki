# frozen_string_literal: true

# Which JMdict words are narrow terms: no priority tag, and every English sense
# belongs to a field (comp, med, ... but not food), is rare or archaic, or is a name. Only
# these may be short entries, core entries without an example
# (docs/org-format.md §19.1). The selector picks them by this rule and the
# validator holds entries to it.
module NarrowTerm
  # JMnedict-style name types as JMdict tags them (not fem/male: in JMdict
  # proper those mark female and male language, not names).
  NAME_MISC = %w[person place surname given company organization work product station group
                 char creat dei doc ev fict leg myth obj oth relig serv ship unclass].freeze
  NAME_POS = %w[n-pr].freeze
  ARCHAIC_MISC = %w[arch obs].freeze
  RARE_MISC = %w[rare].freeze
  EVERYDAY_FIELDS = %w[food].freeze # お結び, お雑煮

  module_function

  # The tags of one sense: parts of speech, miscellaneous, fields.
  def sense?(pos, misc, fields)
    (fields - EVERYDAY_FIELDS).any? || name?(pos, misc) || archaic?(misc) || rare?(misc)
  end

  def name?(pos, misc) = pos.any? { |tag| NAME_POS.include?(tag) } || misc.any? { |tag| NAME_MISC.include?(tag) }

  def archaic?(misc) = misc.any? { |tag| ARCHAIC_MISC.include?(tag) }

  def rare?(misc) = misc.any? { |tag| RARE_MISC.include?(tag) }
end
