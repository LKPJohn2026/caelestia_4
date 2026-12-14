import QtQuick

ApiStrategy {
    property bool isReasoning: false
    
    function buildEndpoint(model: AiModel): string {
        // console.log("[AI] Endpoint: " + model.endpoint);
        return model.endpoint;
    }

    function buildRequestData(model: AiModel, messages, systemPrompt: string, temperature: real, tools: list<var>, filePath: string) {
        let baseData = {
            "model": model.model,
            "messages": [
                {role: "system", content: systemPrompt},
                ...messages.map(message => {
                    const hasFunctionCall = message.functionCall != undefined && message.functionName.length > 0
                    let messageData = {
                        "role": message.role,
                        "content": message.rawContent,
                    }
                    if (hasFunctionCall) {
                        if (message.functionResponse?.length > 0) {
                            messageData.name = message.functionName; // Does the func call also need this name? or just the func output?
                            messageData.role = "tool";
                            messageData.content = message.functionResponse;
                            messageData.tool_call_id = message.functionCall.id
                        }
                    }
                    return messageData
                }),
            ],
            "stream": true,
            "temperature": temperature,
            "tools": tools,
        };
        // console.log("[AI] Request data: ", JSON.stringify(baseData, null, 2));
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

            let newContent = "";

            // caelestia4: a reasoning model sends content as a list of chunks ({type: "thinking", thinking: [...]} and
            // {type: "text", text}) instead of a string: the text of each kind is taken out, never the list itself
            const rawContent = dataJson.choices[0]?.delta?.content || dataJson.message?.content;
            const textOf = (list, type) => (Array.isArray(list) ? list : []).filter(c => c?.type === type && typeof c.text === "string").map(c => c.text).join("");
            const thinkingOf = list => (Array.isArray(list) ? list : []).filter(c => c?.type === "thinking").map(c => textOf(c.thinking, "text")).join("");
            const structured = Array.isArray(rawContent);
            const listed = structured ? [thinkingOf(rawContent), textOf(rawContent, "text")] : null;
            const responseContent = structured ? listed[1] : typeof rawContent === "string" ? rawContent : "";
            const responseReasoning = dataJson.choices[0]?.delta?.reasoning || dataJson.choices[0]?.delta?.reasoning_content
                || (structured ? listed[0] : "");
            // one list with both kinds: the thinking first, the text right after it (below)
            const both = structured && listed[0].length > 0 && listed[1].length > 0;

            // Function call
            if (dataJson.choices[0]?.delta?.tool_calls) {
                const functionCall = dataJson.choices[0].delta.tool_calls[0];
                const functionName = functionCall.function.name;
                const functionArgs = JSON.parse(functionCall.function.arguments) || {}; // Args are given as string???
                const functionId = functionCall.id;
                const newContent = `\n\n[[ Function: ${functionName}(${JSON.stringify(functionArgs, null, 2)}) ]]\n`;
                message.rawContent += newContent;
                message.content += newContent;
                message.functionName = functionName;
                message.functionCall = functionName; 
                return { functionCall: { name: functionName, args: functionArgs, id: functionId } };
            }

            if (both) { // caelestia4: the thinking of this list goes into the think block, which the text then closes
                const lead = isReasoning ? "" : "\n\n<think>\n\n";
                isReasoning = true;
                message.content += lead + responseReasoning;
                message.rawContent += lead + responseReasoning;
            }
            // Thinking?
            if (responseContent && responseContent.length > 0) {
                if (isReasoning) {
                    isReasoning = false;
                    const endBlock = "\n\n</think>\n\n";
                    message.content += endBlock;
                    message.rawContent += endBlock;
                }
                newContent = responseContent;
            } else if (responseReasoning && responseReasoning.length > 0) {
                if (!isReasoning) {
                    isReasoning = true;
                    const startBlock = "\n\n<think>\n\n";
                    message.rawContent += startBlock;
                    message.content += startBlock;
                }
                newContent = responseReasoning;
            }
            if (responseContent && responseContent.trim() !== "") message.sawAnswer = true; // caelestia4

            // Text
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

            if (`dataJson`.done) {
                return { finished: true };
            }
            
        } catch (e) {
            console.log("[AI] Mistral: Could not parse line: ", e);
            message.rawContent += line;
            message.content += line;
            return { failed: true }; // caelestia4: what could not be read is shown, and the reply is not an answer
        }
        
        return {};
    }
    
    function onRequestFinished(message) {
        return {};
    }
    
    function reset() {
        isReasoning = false;
    }

}
