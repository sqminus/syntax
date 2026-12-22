import Foundation

enum CatalogSearch {
  static func results(
    in exercises: [CatalogExercise], query: String, group: MuscleGroup? = nil,
    names: ExerciseNameIndex? = nil, additionalNames: ExerciseNameIndex? = nil
  ) -> [CatalogExercise] {
    let pool = exercises.enumerated().filter { group == nil || $0.element.muscleGroup == group }
    let tokens = queryTokens(query)
    guard !tokens.isEmpty else { return pool.map(\.element) }
    let index = names ?? ExerciseNameIndex(pool.map(\.element))
    let match = index.entry(named: query, fallback: additionalNames)
    let queryPhrase = tokens.joined(separator: " ")
    let canonicalPhrase = match.map {
      tokenize(ExerciseCatalog.key($0.name)).joined(separator: " ")
    }
    let phrase =
      tokens.allSatisfy { minimumSubstringLength($0) == 3 }
      ? canonicalPhrase.flatMap { $0.hasPrefix(queryPhrase) ? nil : $0 } ?? queryPhrase
      : queryPhrase
    let expandedTokens = tokenize(phrase)
    let ranked: [RankedExercise] = pool.compactMap { item in
      if let match, item.element.name == match.name {
        return RankedExercise(exercise: item.element, score: Int.max, index: item.offset)
      }
      return score(item.element, index: item.offset, tokens: expandedTokens, phrase: phrase)
    }
    return ranked.sorted(by: ranksHigher).map(\.exercise)
  }

  static func matchedAlias(for exercise: CatalogExercise, query: String) -> String? {
    let tokens = queryTokens(query)
    guard !tokens.isEmpty else { return nil }
    let phrase = tokens.joined(separator: " ")
    let equipment = ExerciseCatalog.key(exercise.equipment)
    var best = scoreName(exercise.name, equipment: equipment, tokens: tokens, phrase: phrase) ?? 0
    var match: String?
    for alias in ExerciseNameIndex.aliases(for: exercise) {
      guard let score = scoreName(alias, equipment: equipment, tokens: tokens, phrase: phrase),
        score > best
      else { continue }
      best = score
      match = alias
    }
    return match
  }

  static func merged(
    _ exercises: [CatalogExercise], with custom: [CatalogExercise]
  ) -> [CatalogExercise] {
    var seen = Set(exercises.map { ExerciseCatalog.key($0.name) })
    var combined = exercises
    for exercise in custom where seen.insert(ExerciseCatalog.key(exercise.name)).inserted {
      combined.append(exercise)
    }
    return combined
  }

  private static let equipmentAbbreviations = [
    "db": "dumbbell", "bb": "barbell", "kb": "kettlebell",
  ]

  private static func queryTokens(_ query: String) -> [String] {
    let folded = query.folding(options: .widthInsensitive, locale: nil)
    return tokenize(ExerciseCatalog.key(folded)).map { equipmentAbbreviations[$0] ?? $0 }
  }

  private static func score(
    _ exercise: CatalogExercise, index: Int, tokens: [String], phrase: String
  ) -> RankedExercise? {
    let equipment = ExerciseCatalog.key(exercise.equipment)
    let names = [exercise.name] + ExerciseNameIndex.aliases(for: exercise)
    var candidates = names
    if let labels = exercise.labels {
      if let name = labels.name { candidates.append(name) }
      candidates += labels.aliases
    }
    var best = candidates.compactMap {
      scoreName($0, equipment: equipment, tokens: tokens, phrase: phrase)
    }.max()
    // Allow mixed-language tokens to match different fields without promoting
    // a muscle or equipment match over a direct hit on a name or alias.
    if best == nil, let labels = exercise.labels,
      tokens.allSatisfy({
        $0.count >= minimumSubstringLength($0) && labels.searchFields.contains($0)
      })
    {
      let canonical = ExerciseCatalog.key(exercise.name)
      best = tokens.contains(where: { canonical.hasPrefix($0) }) ? 2 : 1
    }
    guard let best else { return nil }
    return RankedExercise(exercise: exercise, score: best, index: index)
  }

  private static func scoreName(
    _ text: String, equipment: String, tokens: [String], phrase: String
  ) -> Int? {
    let nameTokens = tokenize(ExerciseCatalog.key(text))
    let squashed = nameTokens.joined()
    var total = 0
    for token in tokens {
      let found =
        match(token, nameTokens: nameTokens, squashed: squashed)
        ?? (ExerciseNameIndex.singular(token) == ExerciseNameIndex.singular(equipment) ? 30 : nil)
      guard let best = found else { return nil }
      total += best
    }
    let name = nameTokens.joined(separator: " ")
    if name == phrase { total += 500 }
    if name.hasPrefix(phrase) { total += 1000 }
    return total
  }

  private static func match(_ token: String, nameTokens: [String], squashed: String) -> Int? {
    var best = 0
    for part in nameTokens {
      best = max(best, tokenScore(token, part: part))
    }
    if token.count >= minimumSubstringLength(token), squashed.contains(token) {
      best = max(best, 35)
    }
    return best > 0 ? best : nil
  }

  private static func minimumSubstringLength(_ token: String) -> Int {
    token.allSatisfy(\.isASCII) ? 3 : 1
  }

  private static func tokenScore(_ token: String, part: String) -> Int {
    if part == token { return 100 }
    if ExerciseNameIndex.singular(part) == ExerciseNameIndex.singular(token) { return 90 }
    if token.count >= 2, part.hasPrefix(token) { return 60 }
    // A single character can change the implement or movement in Chinese.
    if token.count >= 4, token.allSatisfy(\.isASCII), part.allSatisfy(\.isASCII),
      editDistance(token, part) <= 1
    {
      return 25
    }
    return 0
  }

  private static func ranksHigher(_ lhs: RankedExercise, _ rhs: RankedExercise) -> Bool {
    if lhs.score != rhs.score { return lhs.score > rhs.score }
    return lhs.index < rhs.index
  }

  private static func tokenize(_ text: String) -> [String] {
    text.split { !$0.isLetter && !$0.isNumber }.map { String($0) }
  }

  private static func editDistance(_ left: String, _ right: String) -> Int {
    if abs(left.count - right.count) > 1 { return 2 }
    let a = Array(left)
    let b = Array(right)
    var row = Array(0...b.count)
    for (i, ca) in a.enumerated() {
      var next = [i + 1]
      for (j, cb) in b.enumerated() {
        let change = ca == cb ? 0 : 1
        next.append(min(next[j] + 1, row[j + 1] + 1, row[j] + change))
      }
      row = next
    }
    return row[b.count]
  }
}

private struct RankedExercise {
  var exercise: CatalogExercise
  var score: Int
  var index: Int
}
