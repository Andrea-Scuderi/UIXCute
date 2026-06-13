public protocol AgentLoopProtocol: Actor {
    var lastExecutionReport: AgentExecutionReport? { get }

    @discardableResult
    func run(goal: String) async throws -> AgentExecutionReport

    @discardableResult
    func step(_ instruction: String) async throws -> AgentExecutionReport

    @discardableResult
    func step(_ instruction: String, expecting successCriterion: String) async throws -> AgentExecutionReport

    @discardableResult
    func assert(_ condition: String) async throws -> AgentExecutionReport
}
