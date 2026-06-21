import Foundation
import SwiftData

/// A knowingly-answered research survey (0008, Aella model). Specs are defined in
/// code; only de-identified responses are persisted.
struct SurveyQuestion: Identifiable, Hashable {
    let id = UUID()
    let text: String
    let options: [String]
}

struct SurveySpec: Identifiable, Hashable {
    let id: String
    let title: String
    let intro: String
    let questions: [SurveyQuestion]
}

enum SurveyCatalog {
    static let all: [SurveySpec] = [
        SurveySpec(
            id: "attention-habits-1",
            title: "Your attention habits",
            intro: "A few optional questions for research. Answers are de-identified, stored on your device until you choose to share, and you can withdraw anytime.",
            questions: [
                SurveyQuestion(text: "When you reach for a distracting app, how often do you already know it won't make you feel better?",
                               options: ["Almost never", "Sometimes", "Often", "Almost always"]),
                SurveyQuestion(text: "How do you feel about interventions that pause you before opening an app?",
                               options: ["They help", "Mixed", "They annoy me", "Haven't tried one"]),
                SurveyQuestion(text: "What pulls you to your phone most?",
                               options: ["Boredom", "Avoiding something", "Loneliness", "Genuine need"]),
            ]
        ),
    ]
}

/// De-identified survey response (0008): no device id, no account, no app names —
/// just the survey id and the chosen answers.
@Model
final class SurveyResponse {
    @Attribute(.unique) var id: UUID
    var surveyId: String
    var answers: [String]
    var createdAt: Date

    init(surveyId: String, answers: [String]) {
        self.id = UUID()
        self.surveyId = surveyId
        self.answers = answers
        self.createdAt = Date()
    }
}
