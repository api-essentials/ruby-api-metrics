# frozen_string_literal: true

module RubyApiMetrics
  module SqlGuard
    AEM_PREFIX = "aem:"
    MUTATING_WORD = /\b(insert|update|delete|merge|upsert|replace|truncate|alter|drop|create|grant|revoke|comment|rename|attach|detach|optimize|vacuum|reindex|cluster|analyze|refresh|materialized|set|reset|copy|call|execute|prepare|deallocate|lock|unlock)\b/i

    module_function

    def strip_aem_prefix(q)
      s = q.to_s.strip
      return nil if s.empty?
      return nil unless s[0, AEM_PREFIX.length].downcase == AEM_PREFIX
      rest = s[AEM_PREFIX.length..].to_s.strip
      return nil if rest.empty?
      rest
    end

    def mutating_or_dangerous?(q)
      qq = q.to_s.strip
      return true if qq.empty?

      if qq.include?(";")
        trim = qq.strip
        count = trim.count(";")
        return true unless count == 1 && trim.end_with?(";")
        qq = trim[0..-2].strip
        return true if qq.empty?
      end

      l = qq.downcase
      unless l.start_with?("select") || l.start_with?("with") || l.start_with?("show") || l.start_with?("describe") || l.start_with?("desc") || l.start_with?("explain")
        return true
      end

      qq = qq.lines.map { |line| (idx = line.index("--")) ? line[0...idx] : line }.join
      MUTATING_WORD.match?(qq)
    end
  end
end
