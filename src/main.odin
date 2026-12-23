package main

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
}

Error :: union #shared_nil {
	net.Network_Error,
	net.TCP_Send_Error,
	net.TCP_Recv_Error,
	Harness_Error,
	runtime.Allocator_Error,
	json.Marshal_Error,
}

Role :: enum {
	User,
	Assistent,
}

role_string := [Role]string {
		.User = "user",
		.Assistent = "assistant",
}

Harness_Message :: struct {
	role: Role,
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
		messages[i] = {role_string[msg.role], msg.content}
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

ollama_prompt :: proc(conversation: ^Harness_Conversation) -> Error {
	socket := net.dial_tcp(ADDRESS) or_return
	defer net.close(socket)

	request_string := ollama_build_request(conversation) or_return

	// send 
	_ = net.send_tcp(socket, transmute([]u8)request_string) or_return
	
	answer := strings.builder_make(context.temp_allocator) or_return
	tmp_buf: [4096]u8
	for {
		bytes_read := net.recv_tcp(socket, tmp_buf[:]) or_return
		if bytes_read == 0 do break
		strings.write_bytes(&answer, tmp_buf[:bytes_read])
	}

	// print response
	fmt.println(strings.to_string(answer))

	return nil
}

harness_start_conversation :: proc(model: string, think: bool) -> Harness_Conversation {
	conversation: Harness_Conversation
	conversation.messages = make([dynamic]Harness_Message)
	conversation.model = model
	conversation.think = think
	return conversation
}

harness_conversation_add :: proc(conversation: ^Harness_Conversation, role: Role, msg: string) -> Error {
	arena_allocator := virtual.arena_allocator(&conversation.arena)
	content := strings.clone(msg, arena_allocator) or_return
	append(&conversation.messages, Harness_Message{role, content}) or_return

	return nil
}

run :: proc() -> Error {
	conversation := harness_start_conversation("qwen3:8b", true)

	harness_conversation_add(&conversation, .User, "hello from my toy harness, who are you?") or_return
	defer free_all(context.temp_allocator)
	ollama_prompt(&conversation) or_return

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
