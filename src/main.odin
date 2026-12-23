package main

import "core:bufio"
import "core:os"
import "core:mem/virtual"
import "core:encoding/json"
import "base:runtime"
import "core:net"
import "core:strings"
import "core:fmt"

Message :: struct {
	data: [256]u8,
}

IP :: "127.0.0.1"
PORT :: "11434"
ADDRESS :: IP + ":" + PORT

Harness_Error :: enum {
	None,
	Bad_Response,
}

Error :: union #shared_nil {
	net.Network_Error,
	net.TCP_Send_Error,
	net.TCP_Recv_Error,
	Harness_Error,
	runtime.Allocator_Error,
	json.Marshal_Error,
	json.Unmarshal_Error,
}

Harness_Message :: struct {
	role: string,
	content: string,
}

Harness_Conversation :: struct {
	model: string,
	think: bool,
	messages: [dynamic]Harness_Message,
	arena: virtual.Arena,
}

Harness_State :: struct {
	stream: bool,
}

Ollama_Message :: struct {
	role: string,
	content: string,
}

Ollama_Request :: struct {
	model: string `json:"model"`,
	think: bool `json:"think"`,
	stream: bool `json:"stream"`,
	messages: []Ollama_Message `json:"messages"`,
}

state: Harness_State

ollama_build_http_body :: proc(conversation: ^Harness_Conversation) -> (body: string, err: Error) {
	messages := make([]Ollama_Message, len(conversation.messages), context.temp_allocator) or_return
	for msg, i in conversation.messages {
		messages[i] = {msg.role, msg.content}
	}

	request := Ollama_Request {
		model = conversation.model,
		think = conversation.think,
		stream = state.stream,
		messages = messages,
	}

	data := json.marshal(request, allocator = context.temp_allocator) or_return
	return string(data), nil
}

ollama_build_http_header :: proc(body_len: int) -> (header: string, err: Error) {
	sb := strings.builder_make(context.temp_allocator) or_return
	strings.write_string(&sb, "POST /api/chat HTTP/1.0\r\n")
	strings.write_string(&sb, fmt.tprintf("Host: %s\r\n", ADDRESS))
	strings.write_string(&sb, "Content-Type: application/json\r\n")
	strings.write_string(&sb, fmt.tprintf("Content-Length: %d\r\n", body_len))
	strings.write_string(&sb, "Connection: close\r\n")
	strings.write_string(&sb, "\r\n")
	return strings.to_string(sb), nil
}

ollama_build_request :: proc(request: ^Harness_Conversation) -> (request_string: string, err: Error) {
	body := ollama_build_http_body(request) or_return
	header := ollama_build_http_header(len(body)) or_return

	// write
	sb := strings.builder_make(context.temp_allocator) or_return
	strings.write_string(&sb, header)
	strings.write_string(&sb, body)

	return strings.to_string(sb), nil
}

Ollama_Response :: struct {
	message: Ollama_Message,
}

ollama_prompt :: proc(conversation: ^Harness_Conversation) -> (answer: Ollama_Message, err: Error) {
	socket := net.dial_tcp(ADDRESS) or_return
	defer net.close(socket)

	request_string := ollama_build_request(conversation) or_return

	// send 
	_ = net.send_tcp(socket, transmute([]u8)request_string) or_return
	
	answer_sb := strings.builder_make(context.temp_allocator) or_return
	tmp_buf: [4096]u8
	for {
		bytes_read := net.recv_tcp(socket, tmp_buf[:]) or_return
		if bytes_read == 0 do break
		strings.write_bytes(&answer_sb, tmp_buf[:bytes_read])
	}

	split := strings.index(strings.to_string(answer_sb), "\r\n\r\n")
	if split == -1 do return {}, .Bad_Response

	header := strings.to_string(answer_sb)[:split]
	body := strings.to_string(answer_sb)[split+4:]

	if !strings.has_prefix(header, "HTTP/1.0 200") do return {}, .Bad_Response

	response: Ollama_Response
	json.unmarshal_string(body, &response, allocator = context.temp_allocator) or_return

	return response.message, nil
}

harness_start_conversation :: proc(model: string, think: bool) -> Harness_Conversation {
	conversation: Harness_Conversation
	conversation.messages = make([dynamic]Harness_Message)
	conversation.model = model
	conversation.think = think
	return conversation
}

harness_conversation_add :: proc(conversation: ^Harness_Conversation, role: string, content: string) -> Error {
	arena_allocator := virtual.arena_allocator(&conversation.arena)
	content_copy := strings.clone(content, arena_allocator) or_return
	role_copy := strings.clone(role, arena_allocator) or_return
	append(&conversation.messages, Harness_Message{role_copy, content_copy}) or_return

	return nil
}

run :: proc() -> Error {
	conversation := harness_start_conversation("qwen3:8b", true)

	scanner: bufio.Scanner
	bufio.scanner_init(&scanner, os.to_stream(os.stdin))
	defer bufio.scanner_destroy(&scanner)

	for {
		fmt.print("> ")
		if !bufio.scanner_scan(&scanner) do break

		line := strings.trim_space(bufio.scanner_text(&scanner))
		if line == "" do continue
		if line == "/quit" do break

		fmt.println("you:", line)

		harness_conversation_add(&conversation, "user", line) or_return

		defer free_all(context.temp_allocator)
		response_message := ollama_prompt(&conversation) or_return
		harness_conversation_add(&conversation, response_message.role, response_message.content)
		fmt.println("answer:", response_message.content)
	}


	return nil
}

main :: proc() {
	fmt.println("Hello, world!")

	// state = new(Harness_State)
	state.stream = false

	err := run()
	if err != nil {
		fmt.eprintln("run:", err)
		os.exit(1)
	}

}
