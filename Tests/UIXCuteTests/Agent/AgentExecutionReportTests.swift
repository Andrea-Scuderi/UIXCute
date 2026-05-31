import Testing
@testable import UIXCute

@Test func agentExecutionReport_successPath_recordsTerminateStep() async throws {
    let executor = MockActionExecutor()
    let client = MockBedrockAgentClient()
    client.responses = [.terminate(success: true, reason: "Login verified")]
    let config = UIXCuteConfiguration(maxSteps: 5, totalTimeout: 30)
    let loop = AgentLoop(client: client, executor: executor, configuration: config)

    let report = try await loop.run(goal: "Tap login and verify success")

    #expect(report.goal == "Tap login and verify success")
    #expect(report.steps.count == 1)
    #expect(report.steps[0].stepIndex == 0)
    #expect(report.steps[0].toolName == "terminate")
    #expect(report.steps[0].resultSummary == "Test terminated successfully.")
    if case .success(let reason) = report.outcome {
        #expect(reason == "Goal achieved")
    } else {
        Issue.record("Expected success outcome")
    }
    #expect(report.duration >= 0)
}

@Test func agentExecutionReport_failurePath_recordsStepsAndStoresLastReport() async throws {
    let executor = MockActionExecutor()
    let client = MockBedrockAgentClient()
    client.responses = [
        .toolUse(name: "tap", input: ["label": "Login"]),
        .terminate(success: false, reason: "Login button not found"),
    ]
    let config = UIXCuteConfiguration(maxSteps: 5, totalTimeout: 30)
    let loop = AgentLoop(client: client, executor: executor, configuration: config)

    do {
        try await loop.run(goal: "Tap login")
        Issue.record("Expected throw")
    } catch UIXCuteError.agentTerminatedWithFailure(let reason) {
        #expect(reason == "Login button not found")
    }

    let report = await loop.lastExecutionReport
    #expect(report != nil)
    #expect(report?.steps.count == 2)
    #expect(report?.steps[0].toolName == "tap")
    #expect(report?.steps[1].toolName == "terminate")
    #expect(report?.steps[1].resultSummary == "Test terminated: Login button not found")
    if case .failure(let reason) = report?.outcome {
        #expect(reason == "Login button not found")
    } else {
        Issue.record("Expected failure outcome")
    }
}

@Test func agentExecutionReport_multipleTools_stepsIndexedInOrder() async throws {
    let executor = MockActionExecutor()
    let client = MockBedrockAgentClient()
    client.responses = [
        .toolUse(id: "t1", name: "tap", input: ["label": "Email"]),
        .toolUse(id: "t2", name: "typeText", input: ["text": "user@example.com"]),
        .terminate(success: true, reason: "Done"),
    ]
    let config = UIXCuteConfiguration(maxSteps: 5, totalTimeout: 30)
    let loop = AgentLoop(client: client, executor: executor, configuration: config)

    let report = try await loop.run(goal: "Fill login form")

    #expect(report.steps.count == 3)
    #expect(report.steps[0].stepIndex == 0)
    #expect(report.steps[0].toolName == "tap")
    #expect(report.steps[1].stepIndex == 1)
    #expect(report.steps[1].toolName == "typeText")
    #expect(report.steps[2].stepIndex == 2)
    #expect(report.steps[2].toolName == "terminate")
}

@Test func agentExecutionReport_implicitSuccess_recordsImplicitStep() async throws {
    let executor = MockActionExecutor()
    let client = MockBedrockAgentClient()
    client.responses = [.endTurn]
    let config = UIXCuteConfiguration(maxSteps: 5, totalTimeout: 30)
    let loop = AgentLoop(client: client, executor: executor, configuration: config)

    let report = try await loop.run(goal: "Check screen")

    #expect(report.steps.count == 1)
    #expect(report.steps[0].toolName == "(implicit success)")
    #expect(report.steps[0].resultSummary == "Model ended turn without tool calls.")
    if case .success = report.outcome {} else {
        Issue.record("Expected success outcome")
    }
}

@Test func agentExecutionReport_stepMethod_resetsTracePerCall() async throws {
    let executor = MockActionExecutor()
    let client = MockBedrockAgentClient()
    client.responses = [
        .terminate(success: true, reason: "Step 1 done"),
        .terminate(success: true, reason: "Step 2 done"),
    ]
    let config = UIXCuteConfiguration(maxSteps: 5, totalTimeout: 30)
    let loop = AgentLoop(client: client, executor: executor, configuration: config)

    let report1 = try await loop.step("Do step 1")
    let report2 = try await loop.step("Do step 2")

    #expect(report1.steps.count == 1)
    #expect(report1.steps[0].stepIndex == 0)
    #expect(report2.steps.count == 1)
    #expect(report2.steps[0].stepIndex == 0)
}

@Test func agentExecutionReport_stepInputIsPreserved() async throws {
    let executor = MockActionExecutor()
    let client = MockBedrockAgentClient()
    client.responses = [
        .toolUse(id: "t1", name: "tap", input: ["label": "Submit", "identifier": "submit_btn"]),
        .terminate(success: true, reason: "Done"),
    ]
    let config = UIXCuteConfiguration(maxSteps: 5, totalTimeout: 30)
    let loop = AgentLoop(client: client, executor: executor, configuration: config)

    let report = try await loop.run(goal: "Submit form")

    let tapStep = report.steps[0]
    #expect(tapStep.input["label"] as? String == "Submit")
    #expect(tapStep.input["identifier"] as? String == "submit_btn")
}
