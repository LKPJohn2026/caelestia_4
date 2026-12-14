import QtQuick
import "openaiTools.js" as OpenAiTools

// caelestia4: tool calls are read from the stream and sent back in the format's own shape (openaiTools.js): the
// assistant's tool_calls, then one role "tool" message per call id. Usage is asked for with the stream.
ApiStrategy {
    property bool isReasoning: false
    property var toolCalls: OpenAiTools.newAccumulator() // caelestia4: this reply's tool calls, as they come in
    
    function buildEndpoint(model: AiModel): string {
        // console.log("[AI] Endpoint: " + model.endpoint);
        return model.endpoint;
    }

    function buildRequestData(model: AiModel, messages, systemPrompt: string, temperature: real, tools: list<var>, filePath: string) {
        let baseData = {
            "model": model.model,
            "messages": [
                {role: "system", content: systemPrompt},
                ...OpenAiTools.historyMessages(messages), // caelestia4: calls and their results by call id
            ],
            "stream": true,
            "stream_options": { "include_usage": true }, // caelestia4: without it most servers report no usage in a stream
            "temperature": temperature,
        };
        // Strict OpenAI-compatible providers reject an empty tools array (end-4 PR #3713)
        if (tools?.length > 0) baseData.tools = tools;
        return model.extraParams ? Object.assign({}, baseData, model.extraParams) : baseData;
    }

    function buildAuthorizationHeader(apiKeyEnvVarName: string): string {
        return secretHeader("Authorization", "Bearer ", apiKeyEnvVarName); // caelestia4: not in curl's arguments
    }

    function parseResponseLine(line, message) {
        // Remove 'data: ' prefix if present and trim whitespace
        let cleanData = line.trim();
        if (cleanData.startsWith("data:")) {
            cleanData = cleanData.slice(5).trim();
        }

        // console.log("[AI] OpenAI: Data:", cleanData);
        
        // Handle special cases
        if (!cleanData || cleanData.startsWith(":")) return {};
        if (cleanData === "[DONE]") {
            return { finished: true };
        }
        
        // Real stuff
        try {
            const dataJson = JSON.parse(cleanData);

            // Error response handling
            if (dataJson.error) {
                const errorMsg = `**Error**: ${dataJson.error.message || JSON.stringify(dataJson.error)}`;
                message.rawContent += errorMsg;
                message.content += errorMsg;
                return { finished: true, failed: true }; // caelestia4: an error, not an answer
            }

            // caelestia4: how the provider says this reply ended, kept for its outcome (Link.cleanEnd)
            // (both, when a line carries both: one clean word must not hide a cut in the other)
            for (const ended of [dataJson.choices?.[0]?.finish_reason, dataJson.done_reason])
                if (typeof ended === "string" && ended !== "") message.endReasons = (message.endReasons ?? []).concat([ended]);

            // caelestia4: the sources the reply cites (a model that searches by itself): shown under the reply, and
            // they make the chat count as holding content from outside
            const cited = OpenAiTools.citations(dataJson);
            if (cited.length > 0) {
                const known = message.annotationSources ?? [], merged = [], seen = {};
                for (let i = 0; i < known.length; i++) {
                    merged.push(known[i]);
                    seen[known[i]?.url] = true;
                }
                for (const c of cited) {
                    if (seen[c.url] === true) continue;
                    seen[c.url] = true;
                    merged.push(c);
                }
                message.annotationSources = merged;
            }

            let newContent = "";

            // caelestia4: the usage chunk has an empty choices list
            const delta = dataJson.choices?.[0]?.delta;
            const responseContent = delta?.content || dataJson.message?.content;
            const responseReasoning = delta?.reasoning || delta?.reasoning_content;
            // caelestia4: pieces of tool calls are only collected here; the call is reported once the reply is whole
            // (onRequestFinished), so nothing acts on half of its arguments
            OpenAiTools.feed(toolCalls, delta ?? dataJson.message);

            if (responseContent && responseContent.length > 0) {
                if (isReasoning) {
                    isReasoning = false;
                    const endBlock = "\n\n</think>\n\n";
                    message.content += endBlock;
                    message.rawContent += endBlock;
                }
                newContent = responseContent;
                if (typeof responseContent === "string" && responseContent.trim() !== "") message.sawAnswer = true; // caelestia4
            } else if (responseReasoning && responseReasoning.length > 0) {
                if (!isReasoning) {
                    isReasoning = true;
                    const startBlock = "\n\n<think>\n\n";
                    message.rawContent += startBlock;
                    message.content += startBlock;
                }
                newContent = responseReasoning;
            }

            message.content += newContent;
            message.rawContent += newContent;

            // Usage metadata
            if (dataJson.usage) {
                return {
                    tokenUsage: {
                        input: dataJson.usage.prompt_tokens ?? -1,
                        output: dataJson.usage.completion_tokens ?? -1,
                        total: dataJson.usage.total_tokens ?? -1
                    }
                };
            }

            if (dataJson.done) {
                return { finished: true };
            }
            
        } catch (e) {
            console.log("[AI] OpenAI: Could not parse line: ", e);
            message.rawContent += line;
            message.content += line;
            return { failed: true }; // caelestia4: what could not be read is shown, and the reply is not an answer
        }
        
        return {};
    }
    
    function onRequestFinished(message) {
        // caelestia4: the reply's first tool call is the one acted on. One that can't be read (arguments that are not
        // JSON) is passed on with its error, so the model is told and nothing runs
        const calls = OpenAiTools.finish(toolCalls);
        const call = OpenAiTools.toFunctionCall(calls);
        if (!call) return {};
        if (isReasoning) {
            isReasoning = false;
            const endBlock = "\n\n</think>\n\n";
            message.content += endBlock;
            message.rawContent += endBlock;
        }
        if (call.error) call.errorText = OpenAiTools.errorText(calls[0]);
        return { deferredFunctionCall: call };
    }
    
    function reset() {
        isReasoning = false;
        toolCalls = OpenAiTools.newAccumulator();
    }

}
